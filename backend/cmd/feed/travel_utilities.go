package main

import (
	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/redis/go-redis/v9"
	"golang.org/x/sync/singleflight"
)

// Local drafts for AGENT-113 through AGENT-115. Leave unmounted until AGENT-65
// approves providers, quotas and freshness windows.
type travelUtilities struct {
	server                              *server
	requests                            singleflight.Group
	rate                                func(context.Context, string, string) (exchangeQuote, error)
	weather                             func(context.Context, float64, float64) (travelForecast, error)
	order                               func(context.Context, []itineraryStop) ([]byte, error)
	orderLimit, rateLimit, weatherLimit int64
	rateTTL, weatherTTL, timeout        time.Duration
}

type exchangeQuote struct {
	Rate   string    `json:"rate"`
	Source string    `json:"source"`
	AsOf   time.Time `json:"asOf"`
	Stale  bool      `json:"stale"`
}

type forecastDay struct {
	Date  string  `json:"date"`
	LowC  float64 `json:"lowC"`
	HighC float64 `json:"highC"`
}

type travelForecast struct {
	Source string        `json:"source"`
	AsOf   time.Time     `json:"asOf"`
	Zone   string        `json:"timeZone"`
	Days   []forecastDay `json:"days"`
}

var exchangeDecimal = regexp.MustCompile(`^(0|[1-9][0-9]*)(\.[0-9]+)?$`)
var unsupportedPair = errors.New("unsupported currency pair")

func (q exchangeQuote) valid(now time.Time) bool {
	return q.Source != "" && !q.AsOf.After(now) && now.Sub(q.AsOf) < 24*time.Hour &&
		len(q.Rate) <= 64 && exchangeDecimal.MatchString(q.Rate) && strings.Trim(q.Rate, "0.") != ""
}

func (f travelForecast) valid(now time.Time, ttl time.Duration) bool {
	if f.Source == "" || f.Zone == "" || f.Zone == "Local" || f.AsOf.After(now) || now.Sub(f.AsOf) >= ttl || len(f.Days) != 5 {
		return false
	}
	zone, err := time.LoadLocation(f.Zone)
	if err != nil {
		return false
	}
	today := now.In(zone)
	for i, day := range f.Days {
		if day.Date != today.AddDate(0, 0, i).Format(time.DateOnly) || day.LowC > day.HighC || math.IsNaN(day.LowC+day.HighC) || math.IsInf(day.LowC+day.HighC, 0) {
			return false
		}
	}
	return true
}

func (u *travelUtilities) exchangeRate(w http.ResponseWriter, r *http.Request) {
	from, okFrom := traveldomain.NormalizeExpenseCurrency(r.URL.Query().Get("from"))
	to, okTo := traveldomain.NormalizeExpenseCurrency(r.URL.Query().Get("to"))
	if !okFrom || !okTo || from == to {
		httpx.Error(w, 400, "invalid currency pair")
		return
	}
	if u.rate == nil || u.rateTTL <= 0 || u.rateLimit <= 0 || u.server.redis == nil {
		httpx.Error(w, 503, "exchange unavailable")
		return
	}
	if !u.server.allowFeedWrite(w, r, "travel-exchange", u.rateLimit, 24*time.Hour) {
		return
	}
	key := "travel:exchange:" + from + ":" + to
	result, err, _ := u.requests.Do(key, func() (any, error) {
		// Keep the shared lookup independent of the first caller's cancellation and identity.
		ctx, cancel := context.WithTimeout(context.Background(), u.timeout)
		defer cancel()
		var cached exchangeQuote
		raw, err := u.server.redis.Get(ctx, key).Bytes()
		if err != nil && !errors.Is(err, redis.Nil) {
			return nil, err
		}
		now := time.Now()
		have := json.Unmarshal(raw, &cached) == nil && cached.valid(now)
		if have && now.Sub(cached.AsOf) < u.rateTTL {
			return cached, nil
		}
		q, err := u.rate(ctx, from, to)
		if errors.Is(err, unsupportedPair) {
			return nil, err
		}
		now = time.Now()
		if err != nil || ctx.Err() != nil || !q.valid(now) {
			if have && cached.valid(now) {
				cached.Stale = true
				return cached, nil
			}
			return nil, errors.New("exchange unavailable")
		}
		q.Stale = now.Sub(q.AsOf) >= u.rateTTL
		if have && cached.AsOf.After(q.AsOf) {
			cached.Stale = true
			return cached, nil
		}
		b, _ := json.Marshal(q)
		u.server.redis.Set(ctx, key, b, 24*time.Hour-now.Sub(q.AsOf))
		return q, nil
	})
	if errors.Is(err, unsupportedPair) {
		httpx.Error(w, 400, "unsupported currency pair")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "exchange unavailable")
		return
	}
	httpx.JSON(w, 200, result)
}

func (u *travelUtilities) forecast(w http.ResponseWriter, r *http.Request) {
	lat, e1 := strconv.ParseFloat(r.URL.Query().Get("lat"), 64)
	lon, e2 := strconv.ParseFloat(r.URL.Query().Get("lon"), 64)
	if e1 != nil || e2 != nil || math.IsNaN(lat) || math.IsNaN(lon) || math.Abs(lat) > 90 || math.Abs(lon) > 180 {
		httpx.Error(w, 400, "invalid location")
		return
	}
	if u.weather == nil || u.weatherTTL <= 0 || u.weatherLimit <= 0 || u.server.redis == nil {
		httpx.Error(w, 503, "forecast unavailable")
		return
	}
	if !u.server.allowFeedWrite(w, r, "travel-weather", u.weatherLimit, 24*time.Hour) {
		return
	}
	// Use the same tenth-degree cell for the cache and the provider.
	x, y := int(math.Round(lat*10)), int(math.Round(lon*10))
	key := "travel:forecast:" + strconv.Itoa(x) + ":" + strconv.Itoa(y)
	result, err, _ := u.requests.Do(key, func() (any, error) {
		// Cache lookup and provider work share the rounded-cell key, not the caller.
		ctx, cancel := context.WithTimeout(context.Background(), u.timeout)
		defer cancel()
		raw, err := u.server.redis.Get(ctx, key).Bytes()
		var f travelForecast
		if err == nil && json.Unmarshal(raw, &f) == nil && f.valid(time.Now(), u.weatherTTL) {
			return f, nil
		}
		if err != nil && !errors.Is(err, redis.Nil) {
			return nil, err
		}
		f, err = u.weather(ctx, float64(x)/10, float64(y)/10)
		now := time.Now()
		if err != nil || ctx.Err() != nil || !f.valid(now, u.weatherTTL) {
			return nil, errors.New("forecast unavailable")
		}
		b, _ := json.Marshal(f)
		u.server.redis.Set(ctx, key, b, u.weatherTTL-now.Sub(f.AsOf))
		return f, nil
	})
	if err != nil {
		httpx.Error(w, 503, "forecast unavailable")
		return
	}
	httpx.JSON(w, 200, result)
}

// Only catalogue names and local clock times may leave the itinerary.
// The provider returns zero-based indices, never database identifiers.
type itineraryStop struct {
	Place    string `json:"place"`
	StartsAt string `json:"startsAt,omitempty"`
}
type suggestedStage struct {
	ID       string `json:"id"`
	Version  int64  `json:"version"`
	Position int    `json:"position"`
}

func (u *travelUtilities) suggestStageOrder(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	trip, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	day := r.PathValue("day")
	if _, err := time.Parse(time.DateOnly, day); err != nil {
		httpx.Error(w, 400, "invalid day")
		return
	}
	if u.order == nil || u.orderLimit <= 0 || u.server.redis == nil {
		httpx.Error(w, 503, "suggestions unavailable")
		return
	}
	if !u.server.allowFeedWrite(w, r, "travel-order", u.orderLimit, 24*time.Hour) {
		return
	}
	// Check the same day again after the suggestion. Do not hold locks during inference.
	load := func() ([]suggestedStage, []itineraryStop, error) {
		rows, err := u.server.db.Query(r.Context(), `SELECT i.id::text,i.version,COALESCE(l.name,''),COALESCE(to_char(i.starts_at,'HH24:MI'),'')
 FROM travel_trip_stages i LEFT JOIN places l ON l.id=i.place_id
 WHERE i.user_id=$1 AND i.trip_id=$2::uuid AND i.day=$3::date AND i.deleted_at IS NULL
 ORDER BY i.position,i.starts_at NULLS LAST,i.id LIMIT 201`, c.UserID, trip, day)
		if err != nil {
			return nil, nil, err
		}
		defer rows.Close()
		var stages []suggestedStage
		var stops []itineraryStop
		for rows.Next() {
			var stage suggestedStage
			var stop itineraryStop
			if err := rows.Scan(&stage.ID, &stage.Version, &stop.Place, &stop.StartsAt); err != nil {
				return nil, nil, err
			}
			stages = append(stages, stage)
			stops = append(stops, stop)
		}
		return stages, stops, rows.Err()
	}
	stages, stops, err := load()
	if err != nil {
		httpx.Error(w, 503, "itinerary unavailable")
		return
	}
	if len(stages) == 0 {
		httpx.Error(w, 404, "day unavailable")
		return
	}
	if len(stages) > 200 {
		httpx.Error(w, 400, "too many stages")
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), u.timeout)
	defer cancel()
	raw, err := u.order(ctx, stops)
	var order []*int
	if err != nil || ctx.Err() != nil || len(raw) > 4096 || json.Unmarshal(raw, &order) != nil || len(order) != len(stages) {
		httpx.Error(w, 503, "suggestions unavailable")
		return
	}
	seen := make([]bool, len(stages))
	items := make([]suggestedStage, len(stages))
	for pos, index := range order {
		if index == nil || *index < 0 || *index >= len(stages) || seen[*index] {
			httpx.Error(w, 503, "suggestions unavailable")
			return
		}
		seen[*index] = true
		items[pos] = stages[*index]
		items[pos].Position = pos
	}
	current, _, err := load()
	if err != nil {
		httpx.Error(w, 503, "itinerary unavailable")
		return
	}
	if !slices.Equal(current, stages) {
		httpx.Error(w, 409, "itinerary changed")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items})
}
