package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketCheckoutBatchIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable test database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	fixtureApp := fmt.Sprintf("checkout_batch_fixture_%d", time.Now().UnixNano())
	cfg.ConnConfig.RuntimeParams["application_name"] = fixtureApp
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "checkout-batch-fixture"
	var ids [3]int64
	var tokens [3]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	count := func(want int, q string, args ...any) {
		t.Helper()
		var got int
		if err := db.QueryRow(ctx, q, args...).Scan(&got); err != nil || got != want {
			t.Fatalf("count=%d want=%d err=%v", got, want, err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("checkout_batch_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer func(id int64) { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) }(ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", ids[0])
	const lineCount = 200
	rejectedTitle := fmt.Sprintf("fixture_checkout_reject_%d", stamp)
	// Stock equals the requested quantity for each product. Two buyers
	// competing for all products must not split inventory or oversell.
	exec(`INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status)
 SELECT $1,CASE WHEN i=$2 THEN $3 ELSE 'Sản phẩm '||i END,100+i,'VND',1+i%5,'published'
 FROM generate_series(1,$2::int)i`, ids[0], lineCount, rejectedTitle)
	for _, buyer := range ids[1:] {
		exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) SELECT $1,id,stock FROM market_products WHERE seller_id=$2", buyer, ids[0])
	}
	// A different seller's cart line must survive every checkout of ids[0].
	var unrelated int64
	if err = db.QueryRow(ctx, `INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'unrelated fixture',50,'VND',5,'published') RETURNING id`, ids[2]).Scan(&unrelated); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,1)", ids[1], unrelated)
	var total int64
	if err = db.QueryRow(ctx, "SELECT sum(p.price_amount*c.quantity) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[1], ids[0]).Scan(&total); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	type result struct {
		actor  int
		status int
		order  marketOrder
	}
	callWithContext := func(requestCtx context.Context, actor int, key string) result {
		r := httptest.NewRequest("POST", "/api/marketplace/orders", strings.NewReader(fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":%q}`, ids[0], key))).WithContext(requestCtx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		var o marketOrder
		_ = json.Unmarshal(w.Body.Bytes(), &o)
		return result{actor, w.Code, o}
	}
	call := func(actor int, key string) result {
		return callWithContext(ctx, actor, key)
	}
	untouched := func(t *testing.T) {
		t.Helper()
		count(lineCount, "SELECT count(*) FROM market_products p JOIN market_cart_items c ON c.product_id=p.id WHERE p.seller_id=$1 AND c.buyer_id=$2 AND p.stock=c.quantity", ids[0], ids[1])
		count(0, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
		count(0, "SELECT count(*) FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.seller_id=$1", ids[0])
	}
	// Invalid quote paths must not reserve any inventory.
	exec("UPDATE market_products SET price_unit='USD' WHERE seller_id=$1 AND title=$2", ids[0], rejectedTitle)
	if r := call(1, "batch-mixed-unit"); r.status != 409 {
		t.Fatalf("mixed unit status=%d", r.status)
	}
	untouched(t)
	exec("UPDATE market_products SET price_unit='VND' WHERE seller_id=$1 AND title=$2", ids[0], rejectedTitle)
	exec("UPDATE market_products SET stock=0 WHERE seller_id=$1 AND title=$2", ids[0], rejectedTitle)
	if r := call(1, "batch-unavailable"); r.status != 409 {
		t.Fatalf("unavailable status=%d", r.status)
	}
	exec("UPDATE market_products p SET stock=c.quantity FROM market_cart_items c WHERE p.id=c.product_id AND p.seller_id=$1 AND c.buyer_id=$2", ids[0], ids[1])
	untouched(t)
	// The fixture-only constraint fails the last line after the stock write.
	// Rollback must leave every product and order/notice row untouched.
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2]))
	defer sub.Close()
	for range ids {
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	// Checkout publishes synchronously; all concurrent calls are joined before
	// the marker. Only the seller may receive a committed checkout notification.
	takeEvent := func(want bool) {
		t.Helper()
		wait, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		channel, marker := authx.UserChannel(ids[0]), "checkout-fixture-"+uuid.NewString()
		if n, e := rdb.Publish(wait, channel, marker).Result(); e != nil || n != 1 {
			t.Fatalf("checkout marker subscribers=%d: %v", n, e)
		}
		for {
			ev, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if ev.Channel == channel && ev.Payload == marker {
				break
			}
			if !want || ev.Channel != channel || ev.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatalf("unexpected or duplicate checkout notification: %v", ev)
			}
			want = false
		}
		if want {
			t.Fatal("missing committed checkout notification")
		}
	}
	constraint := fmt.Sprintf("fixture_checkout_batch_%d", stamp)
	exec(fmt.Sprintf("ALTER TABLE market_order_items ADD CONSTRAINT %s CHECK(title <> '%s') NOT VALID", constraint, rejectedTitle))
	defer db.Exec(context.Background(), "ALTER TABLE market_order_items DROP CONSTRAINT IF EXISTS "+constraint)
	if r := call(1, "batch-rollback"); r.status != 503 {
		t.Fatalf("injected line failure status=%d", r.status)
	}
	untouched(t)
	takeEvent(false)
	exec("ALTER TABLE market_order_items DROP CONSTRAINT " + constraint)
	// Force a commit-time failure after cart removal has already run.
	commitFailure := fmt.Sprintf("fixture_checkout_commit_%d", stamp)
	exec(fmt.Sprintf(`CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $f$
 BEGIN IF EXISTS(SELECT 1 FROM market_orders WHERE id=NEW.order_id AND seller_id=%d)
 THEN RAISE EXCEPTION 'fixture checkout commit failure'; END IF; RETURN NEW; END $f$`, commitFailure, ids[0]))
	exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON market_order_history DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION %s()", commitFailure, commitFailure))
	defer db.Exec(context.Background(), "DROP TRIGGER IF EXISTS "+commitFailure+" ON market_order_history; DROP FUNCTION IF EXISTS "+commitFailure+"()")
	if r := call(1, "batch-commit-rollback"); r.status != 503 {
		t.Fatalf("commit failure status=%d", r.status)
	}
	untouched(t)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	takeEvent(false)
	exec("DROP TRIGGER " + commitFailure + " ON market_order_history")
	exec("DROP FUNCTION " + commitFailure + "()")
	validate := func(o marketOrder) {
		t.Helper()
		if o.ID <= 0 || o.AmountTotal != total || o.PriceUnit != "VND" || o.Status != marketOrderPending || !o.InventoryReserved {
			t.Fatal("invalid checkout result")
		}
		count(lineCount, "SELECT count(*) FROM market_order_items WHERE order_id=$1", o.ID)
		count(lineCount, `SELECT count(*) FROM market_order_items i JOIN market_products p ON p.id=i.product_id
 WHERE i.order_id=$1 AND p.seller_id=$2 AND i.title=p.title AND i.unit_price=p.price_amount AND i.quantity=1+(p.price_amount-100)%5 AND p.stock=0`, o.ID, ids[0])
		count(1, "SELECT count(*) FROM market_order_history WHERE order_id=$1 AND status=$2", o.ID, marketOrderPending)
		count(1, "SELECT count(*) FROM market_order_notifications WHERE order_id=$1 AND recipient_role='seller' AND status=$2", o.ID, marketOrderPending)
	}
	out := make(chan result, 2)
	go func() { out <- call(1, "batch-concurrent-a") }()
	go func() { out <- call(2, "batch-concurrent-b") }()
	var won result
	var accepted, unavailable int
	for i := 0; i < 2; i++ {
		select {
		case r := <-out:
			if r.status == 201 {
				accepted++
				won = r
			} else if r.status == 409 {
				unavailable++
			} else {
				t.Fatalf("unexpected concurrent status %d", r.status)
			}
		case <-ctx.Done():
			t.Fatal("concurrent checkout timed out")
		}
	}
	if accepted != 1 || unavailable != 1 {
		t.Fatalf("accepted=%d unavailable=%d", accepted, unavailable)
	}
	validate(won.order)
	count(0, "SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[won.actor], ids[0])
	count(lineCount, "SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[3-won.actor], ids[0])
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	key := "batch-concurrent-a"
	if won.actor == 2 {
		key = "batch-concurrent-b"
	}
	retry := call(won.actor, key)
	if retry.status != 200 || retry.order.ID != won.order.ID {
		t.Fatal("retry created a different order")
	}
	count(1, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	takeEvent(true)
	// Same buyer/key in parallel after replenishing all stock: one order, one
	// use of each item's quantity and one notice, even when both responses succeed.
	exec("UPDATE market_products p SET stock=i.quantity FROM market_order_items i WHERE p.id=i.product_id AND i.order_id=$1", won.order.ID)
	exec(`INSERT INTO market_cart_items(buyer_id,product_id,quantity) SELECT $1,id,stock FROM market_products WHERE seller_id=$2 ON CONFLICT(buyer_id,product_id) DO UPDATE SET quantity=EXCLUDED.quantity`, ids[1], ids[0])
	go func() { out <- call(1, "batch-same-key-75") }()
	go func() { out <- call(1, "batch-same-key-75") }()
	var firstID int64
	accepted = 0
	var reused int
	for i := 0; i < 2; i++ {
		select {
		case r := <-out:
			if r.status == 201 {
				accepted++
				validate(r.order)
			} else if r.status == 200 {
				reused++
			} else {
				t.Fatalf("same-key status %d", r.status)
			}
			if firstID == 0 {
				firstID = r.order.ID
			} else if firstID != r.order.ID {
				t.Fatal("same key produced different orders")
			}
		case <-ctx.Done():
			t.Fatal("same-key checkout timed out")
		}
	}
	if accepted != 1 || reused != 1 {
		t.Fatalf("created=%d reused=%d", accepted, reused)
	}
	count(2, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	count(0, "SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[1], ids[0])
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	takeEvent(true)

	// Deterministically simulate edits after the quote and before cleanup.
	var changed, refreshed int64
	if err = db.QueryRow(ctx, "SELECT min(id),max(id) FROM market_products WHERE seller_id=$1", ids[0]).Scan(&changed, &refreshed); err != nil {
		t.Fatal(err)
	}
	exec("UPDATE market_products SET stock=5 WHERE id IN ($1,$2)", changed, refreshed)
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,1),($1,$3,1)", ids[1], changed, refreshed)
	editFixture := fmt.Sprintf("fixture_checkout_edits_%d", stamp)
	exec(fmt.Sprintf(`CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $f$
 BEGIN IF EXISTS(SELECT 1 FROM market_orders WHERE id=NEW.order_id AND buyer_id=%d AND seller_id=%d) THEN
 IF NEW.product_id=%d THEN UPDATE market_cart_items SET quantity=2,updated_at=updated_at+interval '1 second' WHERE buyer_id=%d AND product_id=NEW.product_id;
 ELSIF NEW.product_id=%d THEN UPDATE market_cart_items SET updated_at=updated_at+interval '1 second' WHERE buyer_id=%d AND product_id=NEW.product_id; END IF;
 END IF; RETURN NEW; END $f$`, editFixture, ids[1], ids[0], changed, ids[1], refreshed, ids[1]))
	exec(fmt.Sprintf("CREATE TRIGGER %s AFTER INSERT ON market_order_items FOR EACH ROW EXECUTE FUNCTION %s()", editFixture, editFixture))
	defer db.Exec(context.Background(), "DROP TRIGGER IF EXISTS "+editFixture+" ON market_order_items; DROP FUNCTION IF EXISTS "+editFixture+"()")
	third := call(1, "batch-preserve-edits")
	if third.status != 201 {
		t.Fatalf("checkout with changed cart status=%d", third.status)
	}
	count(2, "SELECT count(*) FROM market_order_items WHERE order_id=$1 AND quantity=1", third.order.ID)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=2", ids[1], changed)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], refreshed)
	count(2, "SELECT count(*) FROM market_products WHERE id IN ($1,$2) AND stock=4", changed, refreshed)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	takeEvent(true)
	// One unchanged cart snapshot must yield at most one committed order,
	// even when separate devices use different request identities and stock is sufficient.
	exec("DROP TRIGGER " + editFixture + " ON market_order_items")
	exec("DROP FUNCTION " + editFixture + "()")
	exec("UPDATE market_products SET stock=10 WHERE id IN ($1,$2)", changed, refreshed)
	hold, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer hold.Rollback(context.Background())
	if _, err = hold.Exec(ctx, "SELECT id FROM market_products WHERE id IN ($1,$2) ORDER BY id FOR UPDATE", changed, refreshed); err != nil {
		t.Fatal(err)
	}
	type keyedResult struct {
		key string
		result
	}
	finished := make(chan keyedResult, 2)
	for _, key := range []string{"batch-distinct-key-a", "batch-distinct-key-b"} {
		go func() { finished <- keyedResult{key, call(1, key)} }()
	}
	// Wait for both request transactions to be contending, not arbitrary sleeps.
	// This is scoped to this test's connection label in the disposable fixture.
	wait, stop := context.WithTimeout(ctx, 10*time.Second)
	var waiters int
	var waitErr error
	for wait.Err() == nil && waiters < 2 {
		waitErr = db.QueryRow(wait, "SELECT count(*) FROM pg_stat_activity WHERE application_name=$1 AND wait_event_type='Lock'", fixtureApp).Scan(&waiters)
		if waitErr != nil || waiters >= 2 {
			break
		}
		select {
		case <-wait.Done():
		case <-time.After(10 * time.Millisecond):
		}
	}
	stop()
	releaseErr := hold.Rollback(ctx)
	var results []keyedResult
	for i := 0; i < 2; i++ {
		select {
		case r := <-finished:
			results = append(results, r)
		case <-ctx.Done():
			t.Fatal("distinct-key checkout timed out")
		}
	}
	if waitErr != nil || waiters < 2 || releaseErr != nil {
		t.Fatalf("controlled concurrent fixture unavailable: waiters=%d wait=%v release=%v", waiters, waitErr, releaseErr)
	}
	var created keyedResult
	var rejected keyedResult
	createdCount, rejectedCount := 0, 0
	for _, r := range results {
		switch r.status {
		case 201:
			created, createdCount = r, createdCount+1
		case 409:
			rejected, rejectedCount = r, rejectedCount+1
		default:
			t.Fatalf("unexpected distinct-key status=%d", r.status)
		}
	}
	if createdCount != 1 || rejectedCount != 1 {
		t.Fatalf("unchanged cart must yield one checkout: created=%d rejected=%d", createdCount, rejectedCount)
	}
	count(4, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	count(1, "SELECT count(*) FROM market_order_items WHERE order_id=$1 AND product_id=$2 AND quantity=2", created.order.ID, changed)
	count(1, "SELECT count(*) FROM market_order_items WHERE order_id=$1 AND product_id=$2 AND quantity=1", created.order.ID, refreshed)
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=8", changed)
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=9", refreshed)
	count(1, "SELECT count(*) FROM market_order_history WHERE order_id=$1 AND status=$2", created.order.ID, marketOrderPending)
	count(1, "SELECT count(*) FROM market_order_notifications WHERE order_id=$1 AND recipient_role='seller' AND status=$2", created.order.ID, marketOrderPending)
	count(0, "SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[1], ids[0])
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	if replay := call(1, created.key); replay.status != 200 || replay.order.ID != created.order.ID {
		t.Fatal("accepted key did not replay the committed receipt")
	}
	if replay := call(1, rejected.key); replay.status != 409 {
		t.Fatalf("empty cart retry status=%d", replay.status)
	}
	count(4, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	takeEvent(true)
	// A canceled request waiting for the owned fixture inventory must not
	// leave a reservation, a receipt, a cart mutation or a notification.
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,1),($1,$3,2)", ids[1], changed, refreshed)
	var retryTotal int64
	if err = db.QueryRow(ctx, "SELECT sum(p.price_amount*c.quantity) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[1], ids[0]).Scan(&retryTotal); err != nil {
		t.Fatal(err)
	}
	locked, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer locked.Rollback(context.Background())
	if _, err = locked.Exec(ctx, "SELECT id FROM market_products WHERE id=$1 FOR UPDATE", changed); err != nil {
		t.Fatal(err)
	}
	cancelCtx, cancelCheckout := context.WithCancel(ctx)
	defer cancelCheckout()
	cancelled := make(chan result, 1)
	const cancelledKey = "batch-cancelled-before-reservation"
	go func() { cancelled <- callWithContext(cancelCtx, 1, cancelledKey) }()
	probe, stopProbe := context.WithTimeout(ctx, 10*time.Second)
	waiters = 0
	for probe.Err() == nil && waiters == 0 {
		if err = db.QueryRow(probe, "SELECT count(*) FROM pg_stat_activity WHERE application_name=$1 AND wait_event_type='Lock'", fixtureApp).Scan(&waiters); err != nil {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	stopProbe()
	cancelCheckout()
	select {
	case got := <-cancelled:
		if got.status != 503 {
			t.Fatalf("canceled checkout status=%d", got.status)
		}
	case <-ctx.Done():
		t.Fatal("canceled checkout did not return")
	}
	if waiters == 0 || err != nil {
		t.Fatalf("controlled cancellation did not reach the fixture lock: waiters=%d err=%v", waiters, err)
	}
	if err = locked.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	// pgx can destroy a canceled connection asynchronously. Bound the wait
	// for the pool to return to idle rather than requiring instantaneous close.
	poolIdleStart := time.Now()
	idleDeadline := poolIdleStart.Add(5 * time.Second)
	for db.Stat().AcquiredConns() != 0 && time.Now().Before(idleDeadline) {
		time.Sleep(10 * time.Millisecond)
	}
	if borrowed := db.Stat().AcquiredConns(); borrowed != 0 {
		t.Fatalf("canceled checkout left %d borrowed database connections", borrowed)
	}
	t.Logf("canceled checkout pool idle after %s", time.Since(poolIdleStart))
	count(4, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=8", changed)
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=9", refreshed)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], changed)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=2", ids[1], refreshed)
	takeEvent(false)

	recovered := call(1, cancelledKey)
	if recovered.status != 201 || recovered.order.AmountTotal != retryTotal || recovered.order.PriceUnit != "VND" || !recovered.order.InventoryReserved {
		t.Fatalf("retry after cancellation did not create the expected receipt: %d", recovered.status)
	}
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=7", changed)
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=7", refreshed)
	count(2, "SELECT count(*) FROM market_order_items WHERE order_id=$1", recovered.order.ID)
	count(1, "SELECT count(*) FROM market_order_history WHERE order_id=$1 AND status=$2", recovered.order.ID, marketOrderPending)
	count(1, "SELECT count(*) FROM market_order_notifications WHERE order_id=$1 AND recipient_role='seller' AND status=$2", recovered.order.ID, marketOrderPending)
	count(0, "SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE c.buyer_id=$1 AND p.seller_id=$2", ids[1], ids[0])
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=1", ids[1], unrelated)
	if replay := call(1, cancelledKey); replay.status != 200 || replay.order.ID != recovered.order.ID || replay.order.AmountTotal != retryTotal {
		t.Fatal("recovered receipt was not idempotent")
	}
	count(5, "SELECT count(*) FROM market_orders WHERE seller_id=$1", ids[0])
	takeEvent(true)
}
