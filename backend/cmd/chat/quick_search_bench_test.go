package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func BenchmarkQuickSearchUnrelatedUsers(b *testing.B) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		b.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		b.Fatal("benchmark requires a database named test_*")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		b.Fatal(err)
	}
	b.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	prefix := fmt.Sprintf("qbench_%d_", time.Now().UnixNano())
	b.Cleanup(func() {
		if _, err := db.Exec(ctx, "DELETE FROM users WHERE left(username,length($1))=$1", prefix); err != nil {
			b.Error(err)
		}
	})
	var viewer, contact int64
	if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Viewer') RETURNING id", prefix+"v@example.invalid", prefix+"v").Scan(&viewer); err != nil {
		b.Fatal(err)
	}
	if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Needle') RETURNING id", prefix+"c@example.invalid", prefix+"c").Scan(&contact); err != nil {
		b.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", viewer, contact); err != nil {
		b.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", viewer, prefix+"v", "Viewer")
	if err != nil {
		b.Fatal(err)
	}
	handler := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db}).quickChatSearch))
	for _, fixture := range []struct{ size, extraContacts int }{{100, 0}, {10000, 0}, {50000, 0}, {50000, 5000}} {
		name := fmt.Sprintf("%d", fixture.size)
		if fixture.extraContacts > 0 {
			name += "_many_contacts"
		}
		b.Run(name, func(b *testing.B) {
			// Every synthetic name matches; only explicitly connected accounts are visible.
			if _, err := db.Exec(ctx, "INSERT INTO users(email,username,password_hash,display_name) SELECT $1||'u'||g||'@example.invalid',$1||'u'||g,'!','Needle' FROM generate_series(1,$2::int) g ON CONFLICT(username) DO NOTHING", prefix, fixture.size); err != nil {
				b.Fatal(err)
			}
			wantCount := 1
			if fixture.extraContacts > 0 {
				if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT $1,id,$1,'accepted' FROM users WHERE left(username,length($2))=$2 ORDER BY id LIMIT $3 ON CONFLICT DO NOTHING", viewer, prefix+"u", fixture.extraContacts); err != nil {
					b.Fatal(err)
				}
				wantCount = quickSearchLimit
			}
			if _, err := db.Exec(ctx, "ANALYZE users; ANALYZE friend_connections"); err != nil {
				b.Fatal(err)
			}
			search := func() {
				req := httptest.NewRequest("GET", "/api/chat/search?q="+url.QueryEscape("Needle"), nil)
				req.Header.Set("Authorization", "Bearer "+token)
				rec := httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
				var got quickResults
				if rec.Code != 200 || json.Unmarshal(rec.Body.Bytes(), &got) != nil || len(got.Contacts) != wantCount || got.Contacts[0].ID != contact {
					b.Fatalf("unexpected response %d %s", rec.Code, rec.Body.String())
				}
			}
			// Warm prepared statements before measuring sustained requests.
			search()
			latencies := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range latencies {
				start := time.Now()
				search()
				latencies[i] = time.Since(start).Nanoseconds()
			}
			b.StopTimer()
			sort.Slice(latencies, func(i, j int) bool { return latencies[i] < latencies[j] })
			b.ReportMetric(float64(latencies[(len(latencies)-1)/2]), "p50-ns")
			b.ReportMetric(float64(latencies[(len(latencies)*95+99)/100-1]), "p95-ns")
		})
	}
}
