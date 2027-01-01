package main

import (
	"chatnet/internal/authx"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestTravelExchangePrecision(t *testing.T) {
	now := time.Now()
	for _, raw := range []string{"0", "0.000", "-1", "1e6", "NaN", "1.", "01.23"} {
		if (exchangeQuote{Rate: raw, Source: "fixture", AsOf: now}).valid(now) {
			t.Fatalf("accepted %q", raw)
		}
	}
}

func TestTravelWeatherLocalDay(t *testing.T) {
	now := time.Date(2026, 3, 8, 6, 0, 0, 0, time.UTC)
	f := travelForecast{Source: "fixture", AsOf: now, Zone: "America/Los_Angeles"}
	for i := 7; i <= 11; i++ {
		f.Days = append(f.Days, forecastDay{Date: fmt.Sprintf("2026-03-%02d", i)})
	}
	if !f.valid(now, time.Hour) {
		t.Fatal("destination calendar across daylight saving")
	}
	f.Days[0].Date = "2026-03-08"
	if f.valid(now, time.Hour) {
		t.Fatal("UTC day used in place of destination day")
	}
}

func TestTravelUtilitiesIntegration(t *testing.T) {
	s, token := travelTestSession(t)
	ctx := context.Background()
	u := travelUtilities{server: s, timeout: 2 * time.Second, rateLimit: 50, weatherLimit: 50, rateTTL: time.Hour, weatherTTL: time.Hour}
	mux := http.NewServeMux()
	mux.Handle("GET /rate", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(u.exchangeRate)))
	mux.Handle("GET /weather", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(u.forecast)))
	get := func(path string, status int) []byte {
		r := httptest.NewRequest("GET", path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Errorf("%s: got %d want %d", path, w.Code, status)
		}
		return w.Body.Bytes()
	}
	const pair = "/rate?from=usd&to=JPY"
	const area = "/weather?lat=35.682839&lon=139.759455"
	const rateKey = "travel:exchange:USD:JPY"
	const weatherKey = "travel:forecast:357:1398"
	if n, err := s.redis.Exists(ctx, rateKey, weatherKey).Result(); err != nil || n != 0 {
		t.Fatal("fixture needs unused cache keys", err)
	}
	defer s.redis.Del(ctx, rateKey, weatherKey)
	const exact = "123.00000000000000000001"
	var calls atomic.Int32
	u.rate = func(ctx context.Context, from, to string) (exchangeQuote, error) {
		calls.Add(1)
		if from != "USD" || to != "JPY" {
			return exchangeQuote{}, unsupportedPair
		}
		return exchangeQuote{Rate: exact, AsOf: time.Now(), Source: "fixture"}, nil
	}
	var wg sync.WaitGroup
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			var q exchangeQuote
			if json.Unmarshal(get(pair, 200), &q) != nil || q.Rate != exact || q.Stale || q.Source != "fixture" {
				t.Error("wrong decimal or freshness")
			}
		}()
	}
	wg.Wait()
	if calls.Load() != 1 {
		t.Fatalf("%d provider calls", calls.Load())
	}
	get("/rate?from=USD&to=ZZZ", 400)
	get("/rate?from=USD&to=USD", 400)
	put := func(key string, value any) {
		b, err := json.Marshal(value)
		if err != nil {
			t.Fatal(err)
		}
		if err = s.redis.Set(ctx, key, b, time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
	}
	u.rate = func(context.Context, string, string) (exchangeQuote, error) {
		return exchangeQuote{}, errors.New("offline")
	}
	put(rateKey, exchangeQuote{Rate: exact, Source: "fixture", AsOf: time.Now().Add(-23 * time.Hour)})
	var stale exchangeQuote
	if json.Unmarshal(get(pair, 200), &stale) != nil || !stale.Stale || stale.Rate != exact {
		t.Fatal("stale fallback")
	}
	put(rateKey, exchangeQuote{Rate: exact, Source: "fixture", AsOf: time.Now().Add(-24 * time.Hour)})
	get(pair, 503)
	get("/weather?lat=NaN&lon=1", 400)
	var forecast travelForecast
	var weatherCalls atomic.Int32
	u.weather = func(ctx context.Context, lat, lon float64) (travelForecast, error) {
		weatherCalls.Add(1)
		if lat != 35.7 || lon != 139.8 {
			t.Error("precise location leaked")
		}
		if _, ok := authx.ClaimsFromContext(ctx); ok {
			t.Error("user identity leaked")
		}
		select {
		case <-time.After(100 * time.Millisecond):
		case <-ctx.Done():
			return travelForecast{}, ctx.Err()
		}
		now := time.Now().UTC()
		result := travelForecast{Source: "fixture", AsOf: now, Zone: "UTC"}
		for i := 0; i < 5; i++ {
			result.Days = append(result.Days, forecastDay{Date: now.AddDate(0, 0, i).Format(time.DateOnly)})
		}
		return result, nil
	}
	const weatherRequests = 8
	results := make(chan travelForecast, weatherRequests)
	for range weatherRequests {
		wg.Add(1)
		go func() {
			defer wg.Done()
			var f travelForecast
			if json.Unmarshal(get(area, 200), &f) != nil || !f.valid(time.Now(), u.weatherTTL) {
				t.Error("wrong weather result")
			}
			results <- f
		}()
	}
	wg.Wait()
	close(results)
	if weatherCalls.Load() != 1 {
		t.Fatalf("cold same-cell weather requests made %d provider calls", weatherCalls.Load())
	}
	for f := range results {
		if forecast.Source == "" {
			forecast = f
		} else if !f.AsOf.Equal(forecast.AsOf) || f.Source != forecast.Source || f.Zone != forecast.Zone {
			t.Fatal("shared weather response differs")
		}
	}
	u.weather = func(context.Context, float64, float64) (travelForecast, error) {
		return travelForecast{}, errors.New("offline")
	}
	get("/weather?lat=35.69&lon=139.79", 200)
	forecast.AsOf = time.Now().Add(-2 * time.Hour)
	put(weatherKey, forecast)
	get(area, 503)
	u.timeout = 100 * time.Millisecond
	u.rate = func(ctx context.Context, _, _ string) (exchangeQuote, error) {
		<-ctx.Done()
		return exchangeQuote{}, ctx.Err()
	}
	u.weather = func(ctx context.Context, _, _ float64) (travelForecast, error) {
		<-ctx.Done()
		return travelForecast{}, ctx.Err()
	}
	get(pair, 503)
	get(area, 503)
	u.weather = func(context.Context, float64, float64) (travelForecast, error) {
		weatherCalls.Add(1)
		return travelForecast{Source: "fixture", AsOf: time.Now(), Zone: forecast.Zone, Days: forecast.Days}, nil
	}
	beforeRecovery := weatherCalls.Load()
	get(area, 200)
	get(area, 200)
	if weatherCalls.Load() != beforeRecovery+1 {
		t.Fatal("weather failure recovery did not refill the cache once")
	}
	u.rateLimit = 1
	u.weatherLimit = 1
	get(pair, 429)
	get(area, 429)
}

func TestTravelStageSuggestionIntegration(t *testing.T) {
	s, token := travelTestSession(t)
	ctx := t.Context()
	claims, err := authx.Parse(s.jwtSecret, token)
	if err != nil {
		t.Fatal(err)
	}
	trip := uuid.NewString()
	ids := []string{uuid.NewString(), uuid.NewString()}
	if _, err := s.db.Exec(ctx, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2,'private title','private destination','2026-10-05','2026-10-06')`, claims.UserID, trip); err != nil {
		t.Fatal(err)
	}
	for i, id := range ids {
		if _, err := s.db.Exec(ctx, `INSERT INTO travel_trip_stages(user_id,trip_id,id,day,position,place_id,note,name,starts_at)
 VALUES($1,$2,$3,'2026-10-05',$4,'vn-01','private ticket','private name','09:45')`, claims.UserID, trip, id, i); err != nil {
			t.Fatal(err)
		}
	}
	u := travelUtilities{server: s, orderLimit: 30, timeout: time.Second}
	mux := http.NewServeMux()
	mux.Handle("POST /trips/{id}/{day}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(u.suggestStageOrder)))
	call := func(id string, status int) []byte {
		r := httptest.NewRequest("POST", "/trips/"+id+"/2026-10-05", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("got %d want %d: %s", w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	result := "[1,0]"
	u.order = func(ctx context.Context, stops []itineraryStop) ([]byte, error) {
		if _, ok := authx.ClaimsFromContext(ctx); ok {
			t.Fatal("identity passed through")
		}
		b, _ := json.Marshal(stops)
		if len(stops) != 2 || stops[0].StartsAt != "09:45" || stops[0].Place == "" || strings.Contains(string(b), "private") {
			t.Fatalf("unexpected input %s", b)
		}
		return []byte(result), nil
	}
	call(uuid.NewString(), 404)
	var v struct{ Items []suggestedStage }
	if err := json.Unmarshal(call(trip, 200), &v); err != nil || len(v.Items) != 2 || v.Items[0].ID != ids[1] || v.Items[1].ID != ids[0] || v.Items[1].Position != 1 || v.Items[0].Version < 1 {
		t.Fatal("invalid suggestion", v, err)
	}
	for _, result = range []string{"[0]", "[0,1,2]", "[0,0]", "[null,1]", "[0,-1]", "[2,1]", "not json"} {
		call(trip, 503)
	}
	u.timeout = 10 * time.Millisecond
	u.order = func(ctx context.Context, _ []itineraryStop) ([]byte, error) { <-ctx.Done(); return nil, ctx.Err() }
	call(trip, 503)
	u.timeout = 2 * time.Second
	u.order = func(context.Context, []itineraryStop) ([]byte, error) {
		tag, err := s.db.Exec(ctx, "UPDATE travel_trip_stages SET version=version+1 WHERE user_id=$1 AND trip_id=$2 AND id=$3 AND position=0", claims.UserID, trip, ids[0])
		if err != nil || tag.RowsAffected() != 1 {
			t.Fatal("proposal changed itinerary", err)
		}
		return []byte("[1,0]"), nil
	}
	call(trip, 409)
}
