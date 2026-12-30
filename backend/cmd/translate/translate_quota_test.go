package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/ratelimit"
	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

type fakeQuota struct {
	allowed bool
	err     error
	calls   *int
}

func (q fakeQuota) allow(context.Context, int64) (bool, error) {
	*q.calls++
	return q.allowed, q.err
}

func quotaUseCase(q translationQuota, providerErr error, providerCalls *int) translationUseCase {
	info := translationProviderInfo{name: "p", model: "m", style: "auto", configured: true}
	return translationUseCase{
		provider: fakeTranslationProvider{metadata: info, run: func(context.Context, string, string, int) (string, string, error) {
			*providerCalls++
			return "xin chào", "responses", providerErr
		}},
		quota: q,
	}
}

// SOCCO-151: the translate API caps provider calls per user and turns the
// provider's own HTTP 429 into a 429 the clients already understand.
func TestTranslationQuotaGuardsProviderCalls(t *testing.T) {
	input := translateInput{Text: "hello", Target: "vi"}
	for _, tc := range []struct {
		name          string
		quota         fakeQuota
		providerErr   error
		wantErr       error
		wantProviders int
	}{
		{name: "allowed call reaches provider", quota: fakeQuota{allowed: true}, wantProviders: 1},
		{name: "over quota never reaches provider", quota: fakeQuota{allowed: false}, wantErr: errTranslationRateLimited},
		{name: "limiter outage fails closed", quota: fakeQuota{err: errors.New("redis down")}, wantErr: errTranslationQuotaDown},
		{name: "provider 429 is reported as rate limiting", quota: fakeQuota{allowed: true}, providerErr: &aiCallError{Status: 429, Err: errors.New("slow down")}, wantErr: errProviderRateLimited, wantProviders: 1},
		{name: "other provider failures stay 502", quota: fakeQuota{allowed: true}, providerErr: &aiCallError{Status: 500, Err: errors.New("boom")}, wantErr: errTranslationProvider, wantProviders: 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			quotaCalls, providerCalls := 0, 0
			tc.quota.calls = &quotaCalls
			_, err := quotaUseCase(tc.quota, tc.providerErr, &providerCalls).translate(context.Background(), 7, input)
			if !errors.Is(err, tc.wantErr) && err != tc.wantErr {
				t.Fatalf("err = %v, want %v", err, tc.wantErr)
			}
			if providerCalls != tc.wantProviders || quotaCalls != 1 {
				t.Fatalf("provider calls %d (want %d), quota calls %d", providerCalls, tc.wantProviders, quotaCalls)
			}
		})
	}
}

func TestTranslationCacheHitSkipsQuota(t *testing.T) {
	quotaCalls, providerCalls := 0, 0
	uc := quotaUseCase(fakeQuota{allowed: false, calls: &quotaCalls}, nil, &providerCalls)
	uc.cache = fakeTranslationCache{read: func(context.Context, string) (string, error) { return "cached", nil }}
	res, err := uc.translate(context.Background(), 7, translateInput{Text: "hello", Target: "vi"})
	if err != nil || res.cache != "hit" || quotaCalls != 0 || providerCalls != 0 {
		t.Fatalf("res=%+v err=%v quota=%d provider=%d", res, err, quotaCalls, providerCalls)
	}
}

func TestTranslationErrorsMapToHTTP(t *testing.T) {
	for err, want := range map[error]int{
		errTranslationRateLimited:   http.StatusTooManyRequests,
		errProviderRateLimited:      http.StatusTooManyRequests,
		errTranslationQuotaDown:     http.StatusServiceUnavailable,
		errTranslationNotConfigured: http.StatusServiceUnavailable,
		errTranslationProvider:      http.StatusBadGateway,
		errMessageNotFound:          http.StatusNotFound,
		errInvalidText:              http.StatusBadRequest,
	} {
		rec := httptest.NewRecorder()
		writeTranslationError(rec, err)
		if rec.Code != want {
			t.Errorf("%v -> %d, want %d", err, rec.Code, want)
		}
		if hasRetry := rec.Header().Get("Retry-After") != ""; hasRetry != (want == http.StatusTooManyRequests) {
			t.Errorf("%v Retry-After = %q", err, rec.Header().Get("Retry-After"))
		}
	}
}

func TestRedisTranslationQuotaIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("disposable Redis required")
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	ctx := context.Background()
	user := int64(900000 + os.Getpid())
	// A repeated or parallel test must never consume another run's quota.
	// A complete burst must fall within one fixed minute bucket.
attempts:
	for range 3 {
		q := redisTranslationQuota{limiter: ratelimit.Limiter{Redis: rdb}, scope: "translate:test:" + t.Name() + ":" + uuid.NewString(), limit: 3}
		firstBucket := time.Now().Unix() / 60
		defer func() {
			cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
			defer done()
			var keys []string
			for b := firstBucket; b <= time.Now().Unix()/60; b++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%d", q.scope, b, user), fmt.Sprintf("chatnet:rate:%s:%d:%d", q.scope, b, user+1))
			}
			if len(keys) > 0 {
				if err := rdb.Del(cleanup, keys...).Err(); err != nil {
					t.Error("clean translation quota fixture keys failed", err)
				}
			}
		}()
		for i := 1; i <= 4; i++ {
			ok, err := q.allow(ctx, user)
			if err != nil {
				t.Fatal(err)
			}
			if time.Now().Unix()/60 != firstBucket {
				continue attempts
			}
			if ok != (i <= 3) {
				t.Fatalf("call %d allowed=%v", i, ok)
			}
		}
		if ok, err := q.allow(ctx, user+1); err != nil || !ok {
			t.Fatal("quota leaked across users", err)
		}
		return
	}
	t.Fatal("could not verify quota within a single minute bucket")
}
