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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketProductReportsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "market-report-fixture"
	var ids [5]int64
	var names, tokens [5]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("market_report_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i])
		if e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO feed_moderators(user_id) VALUES($1),($2),($3)", ids[0], ids[2], ids[3])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"POST /api/feed/reports": s.reportFeed, "GET /api/feed/moderation/reports": s.listModerationReports,
		"PATCH /api/feed/moderation/reports/{id}":         s.reviewModerationReport,
		"GET /api/feed/moderation/decisions/{id}":         s.myModerationDecision,
		"POST /api/feed/moderation/decisions/{id}/appeal": s.submitModerationAppeal,
		"PATCH /api/feed/moderation/appeals/{id}":         s.resolveModerationAppeal,
		"GET /api/marketplace/products":                   s.marketProducts, "GET /api/marketplace/products/{id}": s.marketProductDetail,
		"POST /api/marketplace/products/{id}/publish": s.marketPublish,
		"PATCH /api/marketplace/products/{id}":        s.marketEditProduct,
		"GET /api/marketplace/cart":                   s.marketCart, "PUT /api/marketplace/cart/{id}": s.marketPutCart,
		"POST /api/marketplace/orders": s.marketCheckout, "GET /api/marketplace/orders/{id}": s.marketOrderDetail,
		"POST /api/marketplace/orders/{id}/reorder":  s.marketReorder,
		"GET /api/marketplace/sellers/{id}/products": s.marketStoreProducts,
	} {
		mux.Handle(pattern, authx.Middleware(secret, h))
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%d %s %s got %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	var product int64
	if e = db.QueryRow(ctx, `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,images)
 VALUES($1,'original product','original description',100,'VND',5,'published',$2::jsonb) RETURNING id`, ids[0], `[{"kind":"image","storageRef":"fixture/image","name":"original.png","mimeType":"image/png"}]`).Scan(&product); e != nil {
		t.Fatal(e)
	}
	productPath := fmt.Sprintf("/api/marketplace/products/%d", product)
	cartPath := fmt.Sprintf("/api/marketplace/cart/%d", product)
	report := fmt.Sprintf(`{"targetType":"product","targetId":%d,"reason":"suspected counterfeit"}`, product)
	req(0, "POST", "/api/feed/reports", report, 404)
	req(1, "POST", "/api/feed/reports", report, 201)
	req(1, "POST", "/api/feed/reports", report, 201)
	var reportID, count int64
	if e = db.QueryRow(ctx, "SELECT min(id),count(*) FROM market_product_reports WHERE reporter_id=$1 AND target_id=$2", ids[1], product).Scan(&reportID, &count); e != nil || count != 1 {
		t.Fatal(reportID, count, e)
	}
	req(0, "PATCH", productPath, `{"title":"edited product","description":"edited description","priceAmount":200,"images":[]}`, 200)
	// Rerunning all migrations with existing reports must keep evidence and remain valid.
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	var snapshot string
	if e = db.QueryRow(ctx, "SELECT product_snapshot::text FROM market_product_reports WHERE id=$1", reportID).Scan(&snapshot); e != nil || !strings.Contains(snapshot, "original.png") || !strings.Contains(snapshot, "original description") || strings.Contains(snapshot, "edited description") {
		t.Fatal(snapshot, e)
	}
	queue := "/api/feed/moderation/reports"
	req(1, "GET", queue, "", 403)
	review := fmt.Sprintf("%s/%d", queue, reportID)
	req(1, "PATCH", review, `{"decision":"remove"}`, 403)
	req(0, "PATCH", review, `{"decision":"remove"}`, 404)
	if b := req(2, "GET", queue, "", 200); !strings.Contains(b, `"reporter":"anonymous"`) || !strings.Contains(b, `"productSnapshot":`) || !strings.Contains(b, "original description") || strings.Contains(b, names[1]) || strings.Contains(b, "edited description") {
		t.Fatal(b)
	}
	req(1, "PUT", cartPath, `{"quantity":1}`, 204)
	orderJSON := req(1, "POST", "/api/marketplace/orders", fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"fixture-market-report"}`, ids[0]), 201)
	var order struct{ ID int64 }
	if e = json.Unmarshal([]byte(orderJSON), &order); e != nil || order.ID == 0 {
		t.Fatal(orderJSON, e)
	}
	orderPath := fmt.Sprintf("/api/marketplace/orders/%d", order.ID)
	req(1, "PUT", cartPath, `{"quantity":1}`, 204)
	req(2, "PATCH", review, `{"decision":"remove","reason":"Policy violation"}`, 200)
	req(2, "PATCH", review, `{"decision":"remove"}`, 409)
	req(1, "GET", productPath, "", 404)
	for _, path := range []string{"/api/marketplace/products", "/api/marketplace/cart", fmt.Sprintf("/api/marketplace/sellers/%d/products", ids[0])} {
		if b := req(1, "GET", path, "", 200); strings.Contains(b, "edited product") {
			t.Fatal("removed product leaked", path, b)
		}
	}
	req(0, "POST", productPath+"/publish", "", 404)
	req(0, "PATCH", productPath, `{"title":"relist attempt"}`, 404)
	req(1, "PUT", cartPath, `{"quantity":1}`, 409)
	req(1, "POST", "/api/marketplace/orders", fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"fixture-market-report-two"}`, ids[0]), 409)
	req(1, "GET", orderPath, "", 200)
	if b := req(1, "POST", orderPath+"/reorder", "", 200); !strings.Contains(b, `"added":[]`) || !strings.Contains(b, `"unavailable":[`) {
		t.Fatal(b)
	}
	var decisionID int64
	if e = db.QueryRow(ctx, "SELECT id FROM moderation_decisions WHERE target_type='product' AND target_id=$1 AND restored_at IS NULL", product).Scan(&decisionID); e != nil {
		t.Fatal(e)
	}
	// Replaying 097 with a decision already recorded must also work.
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	decisionPath := fmt.Sprintf("/api/feed/moderation/decisions/%d", decisionID)
	if b := req(0, "GET", decisionPath, "", 200); strings.Contains(b, names[1]) || strings.Contains(b, "suspected counterfeit") {
		t.Fatal(b)
	}
	req(0, "POST", decisionPath+"/appeal", `{"reason":"Authenticity proof"}`, 201)
	appeal := fmt.Sprintf("/api/feed/moderation/appeals/%d", decisionID)
	req(0, "PATCH", appeal, `{"decision":"restore"}`, 403)
	req(2, "PATCH", appeal, `{"decision":"restore"}`, 403)
	req(3, "PATCH", appeal, `{"decision":"restore"}`, 200)
	req(1, "GET", productPath, "", 200)
	req(1, "GET", orderPath, "", 200)
	// Same user cannot replace the original snapshot on retry after restore.
	req(1, "POST", "/api/feed/reports", report, 201)
	if e = db.QueryRow(ctx, "SELECT status FROM market_product_reports WHERE id=$1", reportID).Scan(&snapshot); e != nil || snapshot != "removed" {
		t.Fatal(snapshot, e)
	}
	for i := 0; i < 10; i++ {
		req(4, "POST", "/api/feed/reports", report, 201)
	}
	req(4, "POST", "/api/feed/reports", report, 429)
}
