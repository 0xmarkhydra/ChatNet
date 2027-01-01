// sample-data creates and removes a fixed synthetic fixture in test databases only.
package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/bcrypt"
)

const marker = "ChatNet sample fixture v1"
const groupName = "Sample weekend group"
const tripName = "Sample three-day trip"
const tripID = "7b6e99d2-bbbc-41a2-85a6-0050f1600165"
const expenseID = "7b6e99d2-bbbc-41a2-85a6-0050f1600265"
const productName = "Sample travel kit"
const orderKey = "sample-fixture-order-v1"
const postText = "Sample weekend feed post"
const storyText = "Sample weekend story"
const eventTitle = "Sample meetup"
const pollTitle = "Sample: choose an activity"
const channelName = "Sample planning"

type fixture struct {
	Users                                                    []int64
	Group, Channel, Poll, Post, Story, Product, Order, Event int64
}

func username(i int) string { return fmt.Sprintf("sovo_sample_%02d", i+1) }
func email(i int) string    { return fmt.Sprintf("sovo-sample-%02d@example.invalid", i+1) }

func requireTestDatabase(ctx context.Context, db interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}) error {
	var database string
	if err := db.QueryRow(ctx, "SELECT current_database()").Scan(&database); err != nil {
		return err
	}
	if !strings.HasPrefix(database, "test_") {
		return errors.New("sample-data refuses databases not starting with test_")
	}
	return nil
}
func findUsers(ctx context.Context, tx pgx.Tx) ([]int64, error) {
	ids := make([]int64, 4)
	found := 0
	for i := range ids {
		var name, mail, bio string
		var count int
		err := tx.QueryRow(ctx, `SELECT count(*),COALESCE(min(id),0),COALESCE(min(username),''),COALESCE(min(email),''),COALESCE(min(bio),'') FROM users WHERE username=$1 OR email=$2`, username(i), email(i)).Scan(&count, &ids[i], &name, &mail, &bio)
		if err != nil {
			return nil, err
		}
		if count == 0 {
			continue
		}
		if count != 1 || name != username(i) || mail != email(i) || bio != marker {
			return nil, errors.New("sample identity collision; no changes made")
		}
		found++
	}
	if found == 0 {
		return nil, nil
	}
	if found != len(ids) {
		return nil, errors.New("partial sample accounts; no changes made")
	}
	return ids, nil
}
func lookup(ctx context.Context, tx pgx.Tx, query string, args ...any) (int64, error) {
	var id int64
	if err := tx.QueryRow(ctx, query, args...).Scan(&id); err != nil {
		return 0, fmt.Errorf("sample record missing or non-unique: %w", err)
	}
	return id, nil
}
func loadFixture(ctx context.Context, tx pgx.Tx, ids []int64) (fixture, error) {
	f := fixture{Users: ids}
	items := []struct {
		dest *int64
		q    string
		args []any
	}{
		{&f.Group, "SELECT min(id) FROM conversations WHERE created_by=$1 AND type='group' AND name=$2 HAVING count(*)=1", []any{ids[0], groupName}},
		{&f.Post, "SELECT min(id) FROM posts WHERE user_id=$1 AND content=$2 HAVING count(*)=1", []any{ids[0], postText}},
		{&f.Story, "SELECT min(id) FROM stories WHERE user_id=$1 AND kind='text' AND text_content=$2 HAVING count(*)=1", []any{ids[1], storyText}},
		{&f.Product, "SELECT min(id) FROM market_products WHERE seller_id=$1 AND title=$2 HAVING count(*)=1", []any{ids[0], productName}},
		{&f.Order, "SELECT min(id) FROM market_orders WHERE buyer_id=$1 AND seller_id=$2 AND idempotency_key=$3 HAVING count(*)=1", []any{ids[1], ids[0], orderKey}},
		{&f.Event, "SELECT min(id) FROM social_events WHERE creator_id=$1 AND title=$2 HAVING count(*)=1", []any{ids[0], eventTitle}},
	}
	for _, v := range items {
		n, e := lookup(ctx, tx, v.q, v.args...)
		if e != nil {
			return f, e
		}
		*v.dest = n
	}
	var err error
	f.Channel, err = lookup(ctx, tx, "SELECT min(id) FROM group_channels WHERE conversation_id=$1 AND name=$2 AND created_by=$3 HAVING count(*)=1", f.Group, channelName, ids[0])
	if err != nil {
		return f, err
	}
	f.Poll, err = lookup(ctx, tx, "SELECT min(id) FROM group_activities WHERE conversation_id=$1 AND title=$2 AND creator_id=$3 AND kind='poll' HAVING count(*)=1", f.Group, pollTitle, ids[0])
	if err != nil {
		return f, err
	}
	var tripExists bool
	err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM travel_trips WHERE user_id=$1 AND id=$2::uuid AND title=$3)", ids[0], tripID, tripName).Scan(&tripExists)
	if err != nil {
		return f, err
	}
	if !tripExists {
		return f, errors.New("sample trip missing")
	}
	return f, nil
}
func seed(ctx context.Context, tx pgx.Tx, pass string) (fixture, error) {
	hash, err := bcrypt.GenerateFromPassword([]byte(pass), bcrypt.DefaultCost)
	if err != nil {
		return fixture{}, err
	}
	f := fixture{Users: make([]int64, 4)}
	for i := range f.Users {
		err = tx.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio,email_verified_at) VALUES($1,$2,$3,$4,$5,NOW()) RETURNING id", email(i), username(i), string(hash), fmt.Sprintf("Sample traveler %d", i+1), marker).Scan(&f.Users[i])
		if err != nil {
			return f, err
		}
	}
	u := f.Users
	if err = tx.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_topic) VALUES('group',$1,$2,'Sample trip') RETURNING id", groupName, u[0]).Scan(&f.Group); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by) VALUES($1,$2,$3) RETURNING id", f.Group, channelName, u[0]).Scan(&f.Channel); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO group_activities(conversation_id,creator_id,kind,title,options) VALUES($1,$2,'poll',$3,'[\"Museum\",\"Park\"]'::jsonb) RETURNING id", f.Group, u[0], pollTitle).Scan(&f.Poll); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'public') RETURNING id", u[0], postText).Scan(&f.Post); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text',$2,'teal') RETURNING id", u[1], storyText).Scan(&f.Story); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,category,item_condition) VALUES($1,$2,'Synthetic kit',120000,'VND',4,'published','other','new') RETURNING id", u[0], productName).Scan(&f.Product); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,120000,'VND','pending_confirmation',TRUE) RETURNING id", u[1], u[0], orderKey).Scan(&f.Order); err != nil {
		return f, err
	}
	if err = tx.QueryRow(ctx, "INSERT INTO social_events(creator_id,title,description,location,starts_at,ends_at) VALUES($1,$2,'Synthetic event','Sample park',NOW()+INTERVAL '2 days',NOW()+INTERVAL '2 days 1 hour') RETURNING id", u[0], eventTitle).Scan(&f.Event); err != nil {
		return f, err
	}
	steps := []struct {
		q    string
		args []any
	}{
		{"INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1,id),GREATEST($1,id),$1,'accepted' FROM unnest($2::bigint[]) id", []any{u[0], u[1:]}},
		{"INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,id,CASE WHEN id=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) id", []any{f.Group, u[0], u}},
		{"INSERT INTO group_activity_votes(activity_id,user_id,option_index) VALUES($1,$2,0),($1,$3,1)", []any{f.Poll, u[1], u[2]}},
		{"INSERT INTO group_activity_events(conversation_id,activity_id,actor_id,kind) VALUES($1,$2,$3,'created'),($1,$2,$4,'voted'),($1,$2,$5,'voted')", []any{f.Group, f.Poll, u[0], u[1], u[2]}},
		{"INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared) VALUES($1,$2::uuid,$3,'Sample destination',CURRENT_DATE+1,CURRENT_DATE+3,TRUE)", []any{u[0], tripID, tripName}},
		{"INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,TRUE)", []any{u[0], tripID, u[1], u[2]}},
		{"INSERT INTO travel_expenses(user_id,trip_id,id,creator_id,paid_by,name,amount_minor,currency,day,split_method,create_hash) VALUES($1,$2::uuid,$3::uuid,$1,$1,'Sample shared meal',300000,'VND',CURRENT_DATE+1,'equal',repeat('0',64))", []any{u[0], tripID, expenseID}},
		{"INSERT INTO travel_expense_shares(user_id,trip_id,expense_id,participant_id,amount_minor) SELECT $1,$2::uuid,$3::uuid,id,100000 FROM unnest($4::bigint[]) id", []any{u[0], tripID, expenseID, u[:3]}},
		{"INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,$3,120000,1)", []any{f.Order, f.Product, productName}},
		{"INSERT INTO market_order_history(order_id,status,actor_role) VALUES($1,'pending_confirmation','buyer')", []any{f.Order}},
		{"INSERT INTO market_order_notifications(order_id,recipient_role,actor_role,status) VALUES($1,'seller','buyer','pending_confirmation')", []any{f.Order}},
	}
	for _, v := range steps {
		if _, err = tx.Exec(ctx, v.q, v.args...); err != nil {
			return f, err
		}
	}
	for i, msg := range []string{"Sample: hello travelers!", "Sample: let's vote on the activity.", "Sample: looking forward to the trip."} {
		if _, err = tx.Exec(ctx, "INSERT INTO messages(conversation_id,user_id,channel_id,text,client_id) VALUES($1,$2,$3,$4,$5)", f.Group, u[i], f.Channel, msg, fmt.Sprintf("sample-fixture-message-%d", i)); err != nil {
			return f, err
		}
	}
	for i, name := range []string{"Sample arrival", "Sample museum visit", "Sample departure"} {
		stage := fmt.Sprintf("7b6e99d2-bbbc-41a2-85a6-0050f16003%02d", i)
		if _, err = tx.Exec(ctx, "INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,name,position,updated_by,updated_at) VALUES($1,$2::uuid,$3::uuid,CURRENT_DATE+($4::int),$5,$5,$6,$1,NOW())", u[0], tripID, stage, i+1, name, i); err != nil {
			return f, err
		}
	}
	return f, nil
}

// Before deleting a parent, lock exactly the selected records and fail if any
// undeleted child FK refers to them. No implicit cascade into unrelated data.
type fkEdge struct {
	schema, table string
	child, parent []string
}

func deleteRows(ctx context.Context, tx pgx.Tx, table, where string, want int, args ...any) error {
	parent := pgx.Identifier{"public", table}.Sanitize()
	rows, err := tx.Query(ctx, "SELECT 1 FROM "+parent+" p WHERE "+where+" FOR UPDATE", args...)
	if err != nil {
		return err
	}
	n := 0
	for rows.Next() {
		n++
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return err
	}
	if want >= 0 && n != want {
		return fmt.Errorf("sample %s count is %d, expected %d; no data removed", table, n, want)
	}
	if n == 0 {
		return nil
	}
	rows, err = tx.Query(ctx, `SELECT ns.nspname,cl.relname,array_agg(ca.attname::text ORDER BY k.ord),array_agg(pa.attname::text ORDER BY k.ord)
 FROM pg_constraint c JOIN pg_class cl ON cl.oid=c.conrelid JOIN pg_namespace ns ON ns.oid=cl.relnamespace
 CROSS JOIN LATERAL unnest(c.conkey,c.confkey) WITH ORDINALITY k(childcol,parentcol,ord)
 JOIN pg_attribute ca ON ca.attrelid=c.conrelid AND ca.attnum=k.childcol
 JOIN pg_attribute pa ON pa.attrelid=c.confrelid AND pa.attnum=k.parentcol
 WHERE c.contype='f' AND c.confrelid=$1::regclass GROUP BY c.oid,ns.nspname,cl.relname`, parent)
	if err != nil {
		return err
	}
	var edges []fkEdge
	for rows.Next() {
		var e fkEdge
		if err = rows.Scan(&e.schema, &e.table, &e.child, &e.parent); err != nil {
			rows.Close()
			return err
		}
		edges = append(edges, e)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return err
	}
	for _, e := range edges {
		join := make([]string, len(e.child))
		for i := range join {
			join[i] = "c." + pgx.Identifier{e.child[i]}.Sanitize() + "=p." + pgx.Identifier{e.parent[i]}.Sanitize()
		}
		var exists bool
		query := "SELECT EXISTS(SELECT 1 FROM " + pgx.Identifier{e.schema, e.table}.Sanitize() + " c JOIN " + parent + " p ON " + strings.Join(join, " AND ") + " WHERE " + where + ")"
		if err = tx.QueryRow(ctx, query, args...).Scan(&exists); err != nil {
			return err
		}
		if exists {
			return fmt.Errorf("sample %s has remaining references in %s; no data removed", table, e.table)
		}
	}
	tag, err := tx.Exec(ctx, "DELETE FROM "+parent+" p WHERE "+where, args...)
	if err != nil {
		return err
	}
	if tag.RowsAffected() != int64(n) {
		return errors.New("sample changed concurrently; no data removed")
	}
	return nil
}
func remove(ctx context.Context, tx pgx.Tx, f fixture) error {
	u := f.Users
	type step struct {
		table, where string
		n            int
		args         []any
	}
	steps := []step{
		{"group_activity_events", "p.activity_id=$1 AND p.conversation_id=$2 AND p.actor_id=ANY($3::bigint[])", 3, []any{f.Poll, f.Group, u}},
		{"group_activity_votes", "p.activity_id=$1 AND p.user_id=ANY($2::bigint[])", 2, []any{f.Poll, u[1:3]}},
		{"group_activities", "p.id=$1 AND p.creator_id=$2 AND p.title=$3", 1, []any{f.Poll, u[0], pollTitle}},
		{"messages", "p.conversation_id=$1 AND p.channel_id=$2 AND p.user_id=ANY($3::bigint[]) AND p.client_id=ANY($4::text[])", 3, []any{f.Group, f.Channel, u[:3], []string{"sample-fixture-message-0", "sample-fixture-message-1", "sample-fixture-message-2"}}},
		{"group_channels", "p.id=$1 AND p.conversation_id=$2 AND p.created_by=$3", 1, []any{f.Channel, f.Group, u[0]}},
		{"conversation_members", "p.conversation_id=$1 AND p.user_id=ANY($2::bigint[])", 4, []any{f.Group, u}},
		{"conversations", "p.id=$1 AND p.created_by=$2 AND p.name=$3", 1, []any{f.Group, u[0], groupName}},
		{"friend_connections", "(p.user_low=$1 AND p.user_high=ANY($2::bigint[]) OR p.user_high=$1 AND p.user_low=ANY($2::bigint[]))", 3, []any{u[0], u[1:]}},
		{"posts", "p.id=$1 AND p.user_id=$2 AND p.content=$3", 1, []any{f.Post, u[0], postText}},
		{"stories", "p.id=$1 AND p.user_id=$2 AND p.text_content=$3", 1, []any{f.Story, u[1], storyText}},
		{"travel_expense_shares", "p.user_id=$1 AND p.trip_id=$2::uuid AND p.expense_id=$3::uuid AND p.participant_id=ANY($4::bigint[])", 3, []any{u[0], tripID, expenseID, u[:3]}},
		{"travel_expenses", "p.user_id=$1 AND p.trip_id=$2::uuid AND p.id=$3::uuid AND p.creator_id=$1", 1, []any{u[0], tripID, expenseID}},
		{"travel_trip_stages", "p.user_id=$1 AND p.trip_id=$2::uuid AND p.id=ANY($3::uuid[])", 3, []any{u[0], tripID, []string{"7b6e99d2-bbbc-41a2-85a6-0050f1600300", "7b6e99d2-bbbc-41a2-85a6-0050f1600301", "7b6e99d2-bbbc-41a2-85a6-0050f1600302"}}},
		{"travel_trip_members", "p.user_id=$1 AND p.trip_id=$2::uuid AND p.member_id=ANY($3::bigint[])", 2, []any{u[0], tripID, u[1:3]}},
		{"travel_trips", "p.user_id=$1 AND p.id=$2::uuid AND p.title=$3", 1, []any{u[0], tripID, tripName}},
		{"market_order_notifications", "p.order_id=$1 AND p.recipient_role='seller' AND p.status='pending_confirmation'", 1, []any{f.Order}},
		{"market_order_history", "p.order_id=$1 AND p.status='pending_confirmation'", 1, []any{f.Order}},
		{"market_order_items", "p.order_id=$1 AND p.product_id=$2", 1, []any{f.Order, f.Product}},
		{"market_orders", "p.id=$1 AND p.buyer_id=$2 AND p.seller_id=$3 AND p.idempotency_key=$4", 1, []any{f.Order, u[1], u[0], orderKey}},
		{"market_products", "p.id=$1 AND p.seller_id=$2 AND p.title=$3", 1, []any{f.Product, u[0], productName}},
		{"social_events", "p.id=$1 AND p.creator_id=$2 AND p.title=$3", 1, []any{f.Event, u[0], eventTitle}},
		// The existing users trigger creates exactly four default categories per
		// account; delete only those known defaults, never custom categories.
		{"conversation_categories", "p.user_id=ANY($1::bigint[]) AND (p.name,p.color) IN (('Gia đình','pink'),('Bạn bè','blue'),('Công việc','orange'),('Trả lời sau','green'))", 16, []any{u}},
		{"conversation_category_defaults", "p.user_id=ANY($1::bigint[])", 4, []any{u}},
		// Sign-ins of these exact fixture accounts are expected during verification.
		{"auth_sessions", "p.user_id=ANY($1::bigint[])", -1, []any{u}},
		{"account_security_events", "p.user_id=ANY($1::bigint[])", -1, []any{u}},
	}
	for _, v := range steps {
		if err := deleteRows(ctx, tx, v.table, v.where, v.n, v.args...); err != nil {
			return err
		}
	}
	// Older travel tables deliberately have non-FK participant and creator IDs.
	// Refuse deletion if sample users were added to any other shared expenses.
	var foreign bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_expenses WHERE creator_id=ANY($1::bigint[]) OR paid_by=ANY($1::bigint[])) OR EXISTS(SELECT 1 FROM travel_expense_shares WHERE participant_id=ANY($1::bigint[]))`, u).Scan(&foreign); err != nil {
		return err
	}
	if foreign {
		return errors.New("sample users have other expense relations; no data removed")
	}
	// Friendship removal creates journal entries in the same transaction.
	// The contact ID is deliberately not a foreign key: explicitly reject
	// any history crossing the fixture boundary before clearing owned rows.
	if err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM contact_sync_changes
 WHERE (owner_id=ANY($1::bigint[])) <> (contact_id=ANY($1::bigint[])))`, u).Scan(&foreign); err != nil {
		return err
	}
	if foreign {
		return errors.New("sample users have other contact journal relations; no data removed")
	}
	if err := deleteRows(ctx, tx, "contact_sync_changes", "p.owner_id=ANY($1::bigint[]) AND p.contact_id=ANY($1::bigint[])", -1, u); err != nil {
		return err
	}
	if err := deleteRows(ctx, tx, "contact_sync_heads", "p.owner_id=ANY($1::bigint[])", -1, u); err != nil {
		return err
	}
	return deleteRows(ctx, tx, "users", "p.id=ANY($1::bigint[]) AND p.bio=$2", 4, u, marker)
}
func applySample(ctx context.Context, db *pgxpool.Pool, action, password string) (string, error) {
	if action != "seed" && action != "delete" {
		return "", errors.New("use seed or delete")
	}
	if err := requireTestDatabase(ctx, db); err != nil {
		return "", err
	}
	if action == "seed" && (len(password) < 8 || len(password) > 72) {
		return "", errors.New("CHATNET_SAMPLE_PASSWORD must be 8 to 72 bytes")
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		return "", err
	}
	defer tx.Rollback(ctx)
	if err = requireTestDatabase(ctx, tx); err != nil {
		return "", err
	}
	if _, err = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended('chatnet:sample-data:v1',0))"); err != nil {
		return "", err
	}
	ids, err := findUsers(ctx, tx)
	if err != nil {
		return "", err
	}
	result := ""
	if action == "seed" {
		if len(ids) == 0 {
			if _, err = seed(ctx, tx, password); err != nil {
				return "", err
			}
			result = "sample created"
		} else {
			if _, err = loadFixture(ctx, tx, ids); err != nil {
				return "", err
			}
			for _, id := range ids {
				var hash string
				if err = tx.QueryRow(ctx, "SELECT password_hash FROM users WHERE id=$1", id).Scan(&hash); err != nil {
					return "", err
				}
				if bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) != nil {
					return "", errors.New("existing sample password differs; no changes made")
				}
			}
			result = "sample already present"
		}
	} else if len(ids) == 0 {
		result = "sample already absent"
	} else {
		f, e := loadFixture(ctx, tx, ids)
		if e != nil {
			return "", e
		}
		if err = remove(ctx, tx, f); err != nil {
			return "", err
		}
		result = "sample removed"
	}
	if err = tx.Commit(ctx); err != nil {
		return "", err
	}
	return result, nil
}
func run() error {
	if len(os.Args) != 2 {
		return errors.New("usage: sample-data seed|delete")
	}
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		return err
	}
	defer db.Close()
	result, err := applySample(ctx, db, os.Args[1], os.Getenv("CHATNET_SAMPLE_PASSWORD"))
	if err != nil {
		return err
	}
	fmt.Println(result)
	return nil
}
func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "sample-data:", err)
		os.Exit(1)
	}
}
