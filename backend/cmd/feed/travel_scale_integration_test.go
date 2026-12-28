package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelRealDataScaleIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	if raceEnabled {
		t.Log("race instrumentation enabled; timings are diagnostic")
	}
	g := testBundledTravelGeography(t)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	var sessionKeys []string
	var fixtureUsers []int64
	firstBucket := time.Now().Unix() / 60
	rememberSession := func(userID int64, sid string) {
		t.Helper()
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", userID, sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", userID, sid),
		}
		probe := append(append([]string(nil), keys...), fmt.Sprintf("chatnet:rate:feed:travel-summary:%d:%d", time.Now().Unix()/60, userID))
		if n, err := rdb.Exists(ctx, probe...).Result(); err != nil || n != 0 {
			t.Fatal("travel scale fixture keys occupied", err)
		}
		sessionKeys = append(sessionKeys, keys...)
		fixtureUsers = append(fixtureUsers, userID)
	}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		for bucket := firstBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range fixtureUsers {
				sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:rate:feed:travel-summary:%d:%d", bucket, uid))
			}
		}
		if len(sessionKeys) > 0 {
			if err := rdb.Del(cleanup, sessionKeys...).Err(); err != nil {
				t.Error("travel scale fixture key cleanup failed", err)
				return
			}
			if n, err := rdb.Exists(cleanup, sessionKeys...).Result(); err != nil || n != 0 {
				t.Error("travel scale fixture keys remain", err)
			}
		}
	}()
	s := &server{db: db, redis: rdb, travelGeo: g, jwtSecret: "travel-scale-test"}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	name := fmt.Sprintf("travel_scale_%d", time.Now().UnixNano())
	var id int64
	if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	var sid string
	if err = db.QueryRow(ctx, `INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+interval '1 hour') RETURNING session_id::text`, name, id).Scan(&sid); err != nil {
		t.Fatal(err)
	}
	rememberSession(id, sid)
	token, err := authx.Sign(s.jwtSecret, id, name, name, sid)
	if err != nil {
		t.Fatal(err)
	}
	path := "/api/feed/travel/passports/" + name
	get := func(path, token string, status int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest("GET", path, nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s: got %d want %d: %s", path, rec.Code, status, rec.Body.String())
		}
		return rec
	}
	get(path, "", 401)
	catalog := get("/api/feed/travel/catalog", token, 200)
	var cat struct {
		ProvincesTotal int `json:"provincesTotal"`
	}
	if err = json.Unmarshal(catalog.Body.Bytes(), &cat); err != nil || cat.ProvincesTotal != 34 {
		t.Fatalf("catalog response: %s", catalog.Body.String())
	}
	// Generate unique, narrowly spaced test coordinates around known city centres.
	// This is test-only data in a disposable DB, never shipped to production.
	insert := func(n int) {
		t.Helper()
		_, err := db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility,publish_location,created_at)
		SELECT $1,'travel scale fixture','public',
		 jsonb_build_object('latitude',CASE i%4 WHEN 0 THEN 21.0285 WHEN 1 THEN 10.7769 WHEN 2 THEN 35.6762 ELSE 13.7563 END + i*0.00000001,
		 'longitude',CASE i%4 WHEN 0 THEN 105.8542 WHEN 1 THEN 106.7009 WHEN 2 THEN 139.6503 ELSE 100.5018 END,
		 'accuracy',25,'capturedAt',to_char(NOW() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')),NOW()
		 FROM generate_series(1,$2::integer) i`, id, n)
		if err != nil {
			t.Fatal(err)
		}
	}
	insert(travelMaxCheckins)
	start := time.Now()
	rec := get(path, token, 200)
	elapsed := time.Since(start)
	var result travelPassport
	if err = json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	if result.GeographyStatus != "ready" || result.ProvincesVisited == nil || *result.ProvincesVisited != 2 || result.CountriesCount == nil || *result.CountriesCount != 3 {
		t.Fatalf("unexpected result: %s", rec.Body.String())
	}
	t.Logf("%d unique check-ins, real geometry, PostgreSQL, session + Redis rate limiter: %s", travelMaxCheckins, elapsed)
	// Free-text location labels are not geographic evidence and must not consume the candidate limit.
	if _, err = db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility)
 SELECT $1,'📍 Text only','public' FROM generate_series(1,$2::integer)`, id, travelMaxCheckins+1); err != nil {
		t.Fatal(err)
	}
	rec = get(path, token, 200)
	if err = json.Unmarshal(rec.Body.Bytes(), &result); err != nil || result.GeographyStatus != "ready" || result.ProvincesVisited == nil || *result.ProvincesVisited != 2 || result.CountriesCount == nil || *result.CountriesCount != 3 {
		t.Fatalf("text-only posts affected passport: %s", rec.Body.String())
	}

	// Independent authenticated viewers concurrently load the same large passport.
	// Default counts visibility must never expose detail arrays to these viewers.
	const viewers = 8
	tokens := make([]string, viewers)
	for i := range tokens {
		viewer := fmt.Sprintf("%s_viewer_%d", name, i)
		var viewerID int64
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, viewer+"@example.invalid", viewer).Scan(&viewerID); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", viewerID)
		var viewerSID string
		if err = db.QueryRow(ctx, `INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+interval '1 hour') RETURNING session_id::text`, viewer, viewerID).Scan(&viewerSID); err != nil {
			t.Fatal(err)
		}
		rememberSession(viewerID, viewerSID)
		tokens[i], err = authx.Sign(s.jwtSecret, viewerID, viewer, viewer, viewerSID)
		if err != nil {
			t.Fatal(err)
		}
	}
	type response struct {
		rec     *httptest.ResponseRecorder
		elapsed time.Duration
	}
	responses := make(chan response, viewers)
	begin := make(chan struct{})
	for _, viewerToken := range tokens {
		go func(token string) {
			<-begin
			start := time.Now()
			req := httptest.NewRequest("GET", path, nil)
			req.Header.Set("Authorization", "Bearer "+token)
			rec := httptest.NewRecorder()
			mux.ServeHTTP(rec, req)
			responses <- response{rec, time.Since(start)}
		}(viewerToken)
	}
	start = time.Now()
	close(begin)
	var slowest time.Duration
	for i := 0; i < viewers; i++ {
		res := <-responses
		slowest = max(slowest, res.elapsed)
		var visitor travelPassport
		if res.rec.Code != 200 || json.Unmarshal(res.rec.Body.Bytes(), &visitor) != nil || visitor.IsOwner || visitor.Visibility != "counts" || visitor.GeographyStatus != "ready" || visitor.ProvincesVisited == nil || *visitor.ProvincesVisited != 2 || visitor.CountriesCount == nil || *visitor.CountriesCount != 3 || visitor.ProvincesTotal != nil || visitor.Provinces != nil || visitor.Countries != nil || visitor.Badges != nil || visitor.Trips != nil || visitor.CurrentTrip != nil {
			t.Errorf("concurrent visitor response: %d %s", res.rec.Code, res.rec.Body.String())
		}
	}
	t.Logf("%d concurrent distinct viewers, %d check-ins + %d text labels: wall=%s slowest=%s", viewers, travelMaxCheckins, travelMaxCheckins+1, time.Since(start), slowest)

	insert(1)
	rec = get(path, token, 200)
	if err = json.Unmarshal(rec.Body.Bytes(), &result); err != nil || result.GeographyStatus != "limit_exceeded" || result.ProvincesVisited != nil || result.CountriesCount != nil {
		t.Fatalf("limit result: %s", rec.Body.String())
	}
	if err = authx.InvalidateSessions(ctx, rdb, id, sid); err != nil {
		t.Fatal(err)
	}
	get(path, token, 401)
	if ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", id, sid)).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
		t.Fatal("passport revocation marker must outlive access token", err)
	}
}
