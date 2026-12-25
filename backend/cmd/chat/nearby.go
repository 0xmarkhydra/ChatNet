package main

import (
	"context"
	"encoding/json"
	"io"
	"math"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/redis/go-redis/v9"
)

const (
	nearbyActiveTTL = 15 * time.Minute
	nearbyCacheTTL  = 7 * 24 * time.Hour
)

var nearbyKeys = []string{"chatnet:nearby:geo", "chatnet:nearby:active-expiry", "chatnet:nearby:cache-expiry"}

// Keep removal, renewal, cache pruning and radius lookup atomic across chat replicas.
// Active visibility expires after 15 minutes, while the last opted-in location is cached
// for longer so repeated scans still work. Manual disable removes both immediately.
var nearbyScript = redis.NewScript(`
local now = tonumber(redis.call('TIME')[1])

local expiredActive = redis.call('ZRANGEBYSCORE', KEYS[2], '-inf', now)
for _, id in ipairs(expiredActive) do
  redis.call('ZREM', KEYS[2], id)
end

local expiredCache = redis.call('ZRANGEBYSCORE', KEYS[3], '-inf', now)
for _, id in ipairs(expiredCache) do
  redis.call('ZREM', KEYS[1], id)
  redis.call('ZREM', KEYS[2], id)
  redis.call('ZREM', KEYS[3], id)
end

if ARGV[1] == 'remove' then
  redis.call('ZREM', KEYS[1], ARGV[2])
  redis.call('ZREM', KEYS[2], ARGV[2])
  redis.call('ZREM', KEYS[3], ARGV[2])
elseif ARGV[1] == 'find' then
  redis.call('GEOADD', KEYS[1], ARGV[3], ARGV[4], ARGV[2])
  redis.call('ZADD', KEYS[2], now + 900, ARGV[2])
  redis.call('ZADD', KEYS[3], now + 604800, ARGV[2])
  redis.call('EXPIRE', KEYS[1], 604800)
  redis.call('EXPIRE', KEYS[2], 604800)
  redis.call('EXPIRE', KEYS[3], 604800)
  local nearby = redis.call('GEOSEARCH', KEYS[1], 'FROMMEMBER', ARGV[2],
    'BYRADIUS', ARGV[5], 'km', 'ASC', 'COUNT', 101, 'WITHDIST')
  local result = {}
  for _, match in ipairs(nearby) do
    table.insert(result, match[1])
    table.insert(result, match[2])
  end
  return result
end
return {}
`)

// Recheck opt-in and presence after the database visibility filter, in one bounded read.
var nearbyMetadataScript = redis.NewScript(`
local result = {}
for i = 1, #ARGV, 2 do
  local id = ARGV[i]
  local cache = redis.call('ZSCORE', KEYS[1], id)
  if cache then
    local active = redis.call('ZSCORE', KEYS[2], id)
    local online = 0
    local presenceIndex = tonumber(ARGV[i + 1])
    if presenceIndex > 0 then
      local found = redis.pcall('EXISTS', KEYS[presenceIndex])
      if type(found) == 'number' then online = found end
    end
    table.insert(result, id)
    table.insert(result, cache)
    table.insert(result, active or '')
    table.insert(result, tostring(online))
  end
end
return result
`)

func validCoordinates(lat, lon float64) bool {
	return !math.IsNaN(lat) && !math.IsNaN(lon) &&
		lat >= -85.05112878 && lat <= 85.05112878 && lon >= -180 && lon <= 180
}

func validNearbyRadius(radiusKm float64) bool {
	return !math.IsNaN(radiusKm) && !math.IsInf(radiusKm, 0) &&
		radiusKm >= 1 && radiusKm <= 50
}

func parseNearbyMatches(found []string, currentUserID int64) ([]int64, map[int64]float64) {
	ids := make([]int64, 0, len(found)/2)
	distances := make(map[int64]float64, len(found)/2)
	for index := 0; index+1 < len(found); index += 2 {
		userID, idErr := strconv.ParseInt(found[index], 10, 64)
		distanceKm, distanceErr := strconv.ParseFloat(found[index+1], 64)
		if idErr == nil && distanceErr == nil && userID != currentUserID {
			ids = append(ids, userID)
			distances[userID] = math.Round(distanceKm*10) / 10
		}
	}
	return ids, distances
}

func (s *server) expireNearby(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			cleanup, cancel := context.WithTimeout(ctx, 5*time.Second)
			_ = nearbyScript.Run(cleanup, s.redis, nearbyKeys, "prune").Err()
			cancel()
		}
	}
}

func (s *server) findNearby(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		Latitude  *float64 `json:"latitude"`
		Longitude *float64 `json:"longitude"`
		RadiusKm  *float64 `json:"radiusKm,omitempty"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || body.Latitude == nil || body.Longitude == nil ||
		!validCoordinates(*body.Latitude, *body.Longitude) || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid coordinates")
		return
	}
	radiusKm := 5.0
	if body.RadiusKm != nil {
		radiusKm = *body.RadiusKm
	}
	if !validNearbyRadius(radiusKm) {
		httpx.Error(w, http.StatusBadRequest, "invalid nearby radius")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	id := strconv.FormatInt(claims.UserID, 10)
	allowed, err := s.redis.SetNX(ctx, "chatnet:nearby:rate:"+id, "1", 10*time.Second).Result()
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
		return
	}
	if !allowed {
		w.Header().Set("Retry-After", "10")
		httpx.Error(w, http.StatusTooManyRequests, "try again in 10 seconds")
		return
	}
	now := time.Now()
	activeUntil := now.Add(nearbyActiveTTL)
	cacheUntil := now.Add(nearbyCacheTTL)
	found, err := nearbyScript.Run(
		ctx, s.redis, nearbyKeys, "find", id, *body.Longitude, *body.Latitude, radiusKm,
	).StringSlice()
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
		return
	}
	ids, distances := parseNearbyMatches(found, claims.UserID)
	type nearbyUser struct {
		ID                int64     `json:"id"`
		Username          string    `json:"username"`
		DisplayName       string    `json:"displayName"`
		Online            bool      `json:"online"`
		NearbyActive      bool      `json:"nearbyActive"`
		DistanceKm        float64   `json:"distanceKm"`
		LocationUpdatedAt time.Time `json:"locationUpdatedAt"`
	}
	users := make([]nearbyUser, 0, len(ids))
	if len(ids) > 0 {
		rows, err := s.db.Query(ctx, `
			SELECT id,username,display_name,show_online_status FROM users
			WHERE id=ANY($1)
			  AND NOT EXISTS(
			    SELECT 1 FROM user_blocks b WHERE
			      (b.blocker_id=$2 AND b.blocked_id=users.id)
			      OR (b.blocker_id=users.id AND b.blocked_id=$2)
			  )
		`, ids, claims.UserID)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
			return
		}
		defer rows.Close()
		type nearbyProfile struct {
			username    string
			displayName string
			showOnline  bool
		}
		profiles := make(map[int64]nearbyProfile, len(ids))
		for rows.Next() {
			var userID int64
			var profile nearbyProfile
			if err := rows.Scan(&userID, &profile.username, &profile.displayName, &profile.showOnline); err != nil {
				httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
				return
			}
			profiles[userID] = profile
		}
		if rows.Err() != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
			return
		}
		rows.Close()
		lookupKeys := make([]string, 2, len(ids)+2)
		lookupKeys[0], lookupKeys[1] = nearbyKeys[2], nearbyKeys[1]
		args := make([]any, 0, 2*len(ids))
		for _, userID := range ids {
			profile, exists := profiles[userID]
			if !exists {
				continue
			}
			presenceIndex := 0
			if profile.showOnline {
				lookupKeys = append(lookupKeys, presenceKey(userID))
				presenceIndex = len(lookupKeys)
			}
			args = append(args, userID, presenceIndex)
		}
		if len(args) > 0 {
			metadata, err := nearbyMetadataScript.Run(ctx, s.redis, lookupKeys, args...).StringSlice()
			if err != nil || len(metadata)%4 != 0 {
				httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
				return
			}
			for i := 0; i < len(metadata); i += 4 {
				userID, idErr := strconv.ParseInt(metadata[i], 10, 64)
				cacheExpiry, cacheErr := strconv.ParseFloat(metadata[i+1], 64)
				profile, exists := profiles[userID]
				if idErr != nil || cacheErr != nil || !exists {
					httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
					return
				}
				activeExpiry, activeErr := strconv.ParseFloat(metadata[i+2], 64)
				if activeErr != nil && metadata[i+2] != "" {
					httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
					return
				}
				locationUpdatedAt := time.Unix(int64(cacheExpiry)-int64(nearbyCacheTTL/time.Second), 0).UTC()
				users = append(users, nearbyUser{
					ID: userID, Username: profile.username, DisplayName: profile.displayName,
					Online: profile.showOnline && metadata[i+3] == "1", NearbyActive: activeErr == nil && activeExpiry > float64(now.Unix()),
					DistanceKm: distances[userID], LocationUpdatedAt: locationUpdatedAt,
				})
			}
		}
	}
	httpx.JSON(w, http.StatusOK, map[string]any{
		"users": users, "expiresAt": activeUntil, "cacheExpiresAt": cacheUntil, "radiusKm": radiusKm,
	})
}

func (s *server) stopNearby(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	if err := nearbyScript.Run(ctx, s.redis, nearbyKeys, "remove", claims.UserID).Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "nearby unavailable")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]bool{"ok": true})
}
