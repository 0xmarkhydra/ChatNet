package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelEmergencyCatalog(t *testing.T) {
	var catalog emergencyCatalog
	dec := json.NewDecoder(strings.NewReader(string(emergencyContactsData)))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&catalog); err != nil {
		t.Fatal(err)
	}
	if !regexp.MustCompile(`^[0-9]{4}-[0-9]{2}-[0-9]{2}\.[1-9][0-9]*$`).MatchString(catalog.Version) {
		t.Fatal("invalid version")
	}
	geography := testBundledTravelGeography(t)
	known := map[string]bool{}
	for _, area := range geography.Areas {
		known[area.Country] = true
	}
	hosts := map[string]bool{"www.acma.gov.au": true, "vietnamembassy.org.au": true, "www.japan.travel": true, "vnembassy-jp.org": true, "english.visitkorea.or.kr": true, "vnembassy-seoul.mofa.gov.vn": true, "www.gov.sg": true, "www.mfa.gov.sg": true, "www.thailand.go.th": true, "vnembassy-bangkok.mofa.gov.vn": true, "www.911.gov": true, "vietnamembassy-usa.org": true, "xaydungchinhsach.chinhphu.vn": true, "congbao.chinhphu.vn": true}
	phone := regexp.MustCompile(`^([0-9]{3,15}|\+[1-9][0-9]{6,14})$`)
	seen := map[string]bool{}
	count := 0
	for _, country := range catalog.Countries {
		if !known[country.CountryCode] || seen[country.CountryCode] || len(country.Contacts) == 0 {
			t.Fatalf("invalid country %s", country.CountryCode)
		}
		seen[country.CountryCode] = true
		for _, contact := range country.Contacts {
			count++
			source, e := url.Parse(contact.SourceURL)
			if e != nil || source.Scheme != "https" || !hosts[source.Host] || source.User != nil || source.Path == "" {
				t.Fatalf("invalid source %s", contact.SourceURL)
			}
			if _, e := time.Parse("2006-01-02", contact.CheckedAt); e != nil || contact.CheckedAt != strings.Split(catalog.Version, ".")[0] {
				t.Fatalf("invalid checked date %s", contact.CheckedAt)
			}
			if !phone.MatchString(contact.Phone) || contact.Label == "" || contact.Kind == "" {
				t.Fatalf("invalid contact %s", country.CountryCode)
			}
			if country.CountryCode == "TH" && contact.Kind == "fire" {
				t.Fatal("unverified Thailand fire contact")
			}
			if country.CountryCode == "VN" && contact.Kind == "consular" {
				t.Fatal("unexpected domestic embassy")
			}
		}
	}
	for _, c := range []string{"AU", "JP", "KR", "SG", "TH", "US", "VN"} {
		if !seen[c] {
			t.Fatal("missing country", c)
		}
	}
	if count != 25 {
		t.Fatalf("got %d contacts", count)
	}
}

func travelTestSession(t *testing.T) (*server, string) {
	t.Helper()
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable test database required")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	name := fmt.Sprintf("emergency_%d", time.Now().UnixNano())
	var id int64
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if _, e := db.Exec(c, "DELETE FROM users WHERE id=$1", id); e != nil {
			t.Error(e)
		}
	})
	sid := uuid.NewString()
	firstBucket := time.Now().Unix() / 86400
	sessionKeys := []string{
		fmt.Sprintf("chatnet:auth:session:active:%d:%s", id, sid),
		fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", id, sid),
	}
	scopes := []string{"travel-exchange", "travel-weather", "travel-order"}
	keys := append([]string{}, sessionKeys...)
	for _, scope := range scopes {
		keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, firstBucket, id))
	}
	if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
		t.Fatalf("fixture needs unused rate and session keys: %d %v", n, e)
	}
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		for bucket := firstBucket + 1; bucket <= time.Now().Unix()/86400; bucket++ {
			for _, scope := range scopes {
				keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, id))
			}
		}
		if e := rdb.Del(c, keys...).Err(); e != nil {
			t.Error(e)
			return
		}
		if n, e := rdb.Exists(c, keys...).Result(); e != nil || n != 0 {
			t.Errorf("fixture keys remain: %d %v", n, e)
		}
	})
	if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", id, sid); err != nil {
		t.Fatal(err)
	}
	const secret = "emergency-fixture"
	token, err := authx.Sign(secret, id, name, name, sid)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	return s, token
}
func TestTravelEmergencyIntegration(t *testing.T) {
	s, token := travelTestSession(t)
	ctx := t.Context()
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	for _, tc := range []struct {
		code, token string
		status      int
	}{{"AU", token, 200}, {"jp", token, 200}, {"GB", token, 404}, {"ZZZ", token, 404}, {"AU", "", 401}} {
		r := httptest.NewRequest("GET", "/api/feed/travel/emergency/"+tc.code, nil).WithContext(ctx)
		if tc.token != "" {
			r.Header.Set("Authorization", "Bearer "+tc.token)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != tc.status {
			t.Fatalf("%s: got %d want %d: %s", tc.code, w.Code, tc.status, w.Body.String())
		}
		if tc.status == 200 {
			var v struct {
				Version string `json:"version"`
				emergencyCountry
			}
			if e := json.Unmarshal(w.Body.Bytes(), &v); e != nil {
				t.Fatal(e)
			}
			if v.Version != "2026-12-23.1" || v.CountryCode != strings.ToUpper(tc.code) || len(v.Contacts) == 0 || w.Header().Get("Cache-Control") != "private, max-age=86400" {
				t.Fatal("bad response", w.Body.String())
			}
			if tc.code == "AU" && v.Contacts[0].Phone != "000" {
				t.Fatal("leading zeros lost")
			}
		} else if tc.status == 404 && strings.Contains(w.Body.String(), "\"contacts\"") {
			t.Fatal("unexpected fallback")
		}
	}
}
