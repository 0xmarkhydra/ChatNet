package database

import (
	"bytes"
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Construct the legacy saved-place table using the original embedded SQL.
// Separate schemas allow both historical layouts to be exercised without
// replacing shared test tables or touching a developer's data.
func TestMigratePreservesLegacyDomainData(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid disposable database configuration")
	}
	// The fixture creates and drops only its own isolated schema. Restrict it
	// to the same local disposable databases used by backend CI and local QA.
	if cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "test_d" && cfg.ConnConfig.Database != "chatnet_it") {
		t.Fatal("legacy data fixture requires a local test_d or chatnet_it database")
	}
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close()
	for _, layout := range []string{"custom", "catalogue", "ambiguous"} {
		t.Run(layout, func(t *testing.T) {
			schema := "upgrade_" + uuid.NewString()[:8]
			identifier := pgx.Identifier{schema}.Sanitize()
			if _, err := admin.Exec(ctx, "CREATE SCHEMA "+identifier); err != nil {
				t.Fatal(err)
			}
			defer func() {
				cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
				defer stop()
				if _, err := admin.Exec(cleanup, "DROP SCHEMA "+identifier+" CASCADE"); err != nil {
					t.Errorf("drop owned fixture schema: %v", err)
				}
			}()
			local := cfg.Copy()
			local.ConnConfig.RuntimeParams["search_path"] = schema
			pool, err := pgxpool.NewWithConfig(ctx, local)
			if err != nil {
				t.Fatal(err)
			}
			defer pool.Close()
			var actual string
			if err := pool.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
				t.Fatal("fixture is not scoped to its own schema")
			}
			exec := func(sql string, args ...any) {
				t.Helper()
				if _, err := pool.Exec(ctx, sql, args...); err != nil {
					t.Fatal(err)
				}
			}
			read := func(sql string, args ...any) []byte {
				t.Helper()
				var b []byte
				if err := pool.QueryRow(ctx, sql, args...).Scan(&b); err != nil {
					t.Fatal(err)
				}
				return b
			}
			exec(schemaSQL)
			exec(socialEventsSQL)
			// Simulate the state immediately before the history visibility column.
			exec("ALTER TABLE conversation_members DROP COLUMN history_hidden")
			exec("INSERT INTO users(id,email,username,password_hash,display_name) VALUES(101,'u101@example.invalid','u101','!','Đà Lạt'),(102,'u102@example.invalid','u102','!','東京')")
			// The 028 table before 044 adds pinned_badge.
			exec(`CREATE TABLE travel_passport_settings (
				user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
				visibility TEXT NOT NULL DEFAULT 'counts' CHECK (visibility IN ('private','counts','details'))
			)`)
			exec("INSERT INTO travel_passport_settings(user_id,visibility) VALUES(101,'private')")
			exec("INSERT INTO conversations(id,type,name,created_by) VALUES(201,'group','旅',101)")
			exec("INSERT INTO conversation_members(conversation_id,user_id,role,last_read_message_id,cleared_through_message_id) VALUES(201,101,'owner',302,301),(201,102,'member',301,0)")
			exec("INSERT INTO messages(id,conversation_id,user_id,text,client_id,request_fingerprint) VALUES(301,201,101,'old message','old-client-1',repeat('a',64)),(302,201,102,'reply','old-client-2',repeat('b',64))")
			exec("UPDATE messages SET reply_to_message_id=301 WHERE id=302")
			exec("INSERT INTO message_attachments(id,message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES(401,301,'s3://fixture/object','旅.pdf','application/pdf',42,'file')")
			exec("INSERT INTO posts(id,user_id,content,visibility,topic_name,topic_key) VALUES(501,101,'private legacy','private','Du lịch','du lịch')")
			exec("INSERT INTO market_products(id,seller_id,title,price_amount,price_unit,stock,status) VALUES(601,102,'ticket',123456,'VND',7,'published')")
			exec("INSERT INTO market_orders(id,buyer_id,seller_id,idempotency_key,amount_total,price_unit) VALUES(701,101,102,'old-checkout',246912,'VND')")
			exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES(701,601,'ticket',123456,2)")
			exec("INSERT INTO social_events(id,creator_id,title,starts_at) VALUES(801,101,'old event','2027-01-01T00:00:00Z')")
			exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES(801,102,'going')")
			var legacyPlace []byte
			if layout == "catalogue" {
				exec(placesSQL)
				exec("INSERT INTO saved_places(user_id,place_id,created_at) VALUES(101,'vn-01','2026-01-01T00:00:00Z')")
			} else {
				exec(savedPlacesSQL)
				exec("INSERT INTO saved_places(user_id,place_key,name,category,address,note,lat,lng,created_at) VALUES(101,'legacy','旅','food','Đà Lạt','only mine',11.94,108.43,'2026-01-01T00:00:00Z')")
			}
			legacyPlace = read("SELECT to_jsonb(s) FROM saved_places s WHERE user_id=101")
			// Compare independent projections, excluding only columns explicitly
			// transformed by documented migrations. Exact values, including
			// idempotency keys and stock, must survive.
			snapshots := []string{
				"SELECT jsonb_agg(jsonb_build_array(id,email,username,password_hash,display_name) ORDER BY id) FROM users",
				"SELECT jsonb_agg(jsonb_build_array(conversation_id,user_id,role,last_read_message_id,cleared_through_message_id) ORDER BY user_id) FROM conversation_members",
				"SELECT jsonb_agg(jsonb_build_array(id,conversation_id,user_id,text,client_id,request_fingerprint,reply_to_message_id,created_at) ORDER BY id) FROM messages",
				"SELECT to_jsonb(a) FROM message_attachments a",
				"SELECT jsonb_build_array(id,user_id,content,visibility,topic_name,topic_key) FROM posts WHERE id=501",
				"SELECT jsonb_build_array(id,seller_id,title,price_amount,price_unit,stock,status) FROM market_products WHERE id=601",
				"SELECT jsonb_build_array(id,buyer_id,seller_id,idempotency_key,amount_total,price_unit,created_at) FROM market_orders WHERE id=701",
				"SELECT to_jsonb(i) FROM market_order_items i",
				"SELECT jsonb_build_array(id,creator_id,title,starts_at) FROM social_events WHERE id=801",
				"SELECT to_jsonb(r) FROM social_event_rsvps r",
			}
			before := make([][]byte, len(snapshots))
			for i, sql := range snapshots {
				before[i] = read(sql)
			}
			if layout == "ambiguous" {
				exec("CREATE TABLE saved_custom_places AS SELECT * FROM saved_places")
				if err := Migrate(ctx, pool); err == nil {
					t.Fatal("ambiguous legacy layouts must stop safely")
				}
				for _, table := range []string{"saved_places", "saved_custom_places"} {
					if got := read("SELECT to_jsonb(s) FROM " + table + " s WHERE user_id=101"); !bytes.Equal(got, legacyPlace) {
						t.Fatalf("failed migration changed %s", table)
					}
				}
				for i, sql := range snapshots {
					if !bytes.Equal(read(sql), before[i]) {
						t.Fatalf("failed migration changed domain snapshot %d", i)
					}
				}
				return
			}
			legacyTable := "saved_custom_places"
			if layout == "catalogue" {
				legacyTable = "saved_places"
			}
			for pass := 1; pass <= 2; pass++ {
				if err := Migrate(ctx, pool); err != nil {
					t.Fatalf("upgrade run %d: %v", pass, err)
				}
				for i, sql := range snapshots {
					if !bytes.Equal(read(sql), before[i]) {
						t.Fatalf("upgrade run %d changed domain snapshot %d", pass, i)
					}
				}
				if !bytes.Equal(read("SELECT to_jsonb(s) FROM "+legacyTable+" s WHERE user_id=101"), legacyPlace) {
					t.Fatalf("upgrade run %d lost or changed saved place", pass)
				}
				for _, check := range []struct{ sql, want string }{
					{"SELECT to_jsonb(history_hidden) FROM conversation_members WHERE conversation_id=201 AND user_id=101", "true"},
					{"SELECT to_jsonb(history_hidden) FROM conversation_members WHERE conversation_id=201 AND user_id=102", "false"},
					{"SELECT to_jsonb(topic_keys) FROM posts WHERE id=501", `["du lịch"]`},
					{"SELECT jsonb_build_array(status,inventory_reserved) FROM market_orders WHERE id=701", `["pending_confirmation", false]`},
					{"SELECT to_jsonb(count(*)) FROM market_order_history WHERE order_id=701 AND status='pending_confirmation'", "1"},
					{"SELECT to_jsonb(visibility) FROM social_events WHERE id=801", `"public"`},
					{"SELECT to_jsonb(visibility) FROM travel_passport_settings WHERE user_id=101", `"private"`},
				} {
					if got := string(read(check.sql)); got != check.want {
						t.Fatalf("upgrade run %d: %s, got %s want %s", pass, check.sql, got, check.want)
					}
				}
				if pass == 1 {
					if got := string(read("SELECT COALESCE(to_jsonb(pinned_badge),'null'::jsonb) FROM travel_passport_settings WHERE user_id=101")); got != "null" {
						t.Fatalf("migration 044 changed the default badge: %s", got)
					}
					exec("UPDATE travel_passport_settings SET pinned_badge='fixture-badge' WHERE user_id=101")
					exec("INSERT INTO post_thread_parts(post_id,position,content) VALUES(501,2,'continuation')")
				} else {
					if got := string(read("SELECT to_jsonb(pinned_badge) FROM travel_passport_settings WHERE user_id=101")); got != `"fixture-badge"` {
						t.Fatalf("migration 044 changed the saved badge: %s", got)
					}
					if got := string(read("SELECT to_jsonb(content) FROM post_thread_parts WHERE post_id=501 AND position=2")); got != `"continuation"` {
						t.Fatalf("migration 043 changed the continuation: %s", got)
					}
				}
			}
			// Both independent contracts still accept writes after upgrade. A
			// legacy custom serial must advance rather than overwrite old rows.
			if layout == "custom" {
				var oldID, newID int64
				if err := pool.QueryRow(ctx, "SELECT id FROM saved_custom_places WHERE user_id=101 AND place_key='legacy'").Scan(&oldID); err != nil {
					t.Fatal(err)
				}
				if err := pool.QueryRow(ctx, "INSERT INTO saved_custom_places(user_id,place_key,name) VALUES(101,'new','new') RETURNING id").Scan(&newID); err != nil || newID <= oldID {
					t.Fatalf("custom place sequence was not retained: %d %d, %v", oldID, newID, err)
				}
				exec("INSERT INTO saved_places(user_id,place_id) VALUES(101,'vn-01')")
			} else {
				exec("INSERT INTO saved_custom_places(user_id,place_key,name) VALUES(101,'new','new')")
				exec("INSERT INTO saved_places(user_id,place_id) VALUES(101,'vn-79')")
			}
			if !bytes.Equal(read("SELECT to_jsonb(s) FROM "+legacyTable+" s WHERE user_id=101 AND "+map[string]string{"custom": "place_key='legacy'", "catalogue": "place_id='vn-01'"}[layout]), legacyPlace) {
				t.Fatalf("legacy layout %s changed after new writes", layout)
			}
		})
	}
}
