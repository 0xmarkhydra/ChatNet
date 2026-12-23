package main

import (
	"context"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"
)

type fakeTranslationProvider struct {
	metadata translationProviderInfo
	run      func(context.Context, string, string, int) (string, string, error)
}

func (f fakeTranslationProvider) info() translationProviderInfo { return f.metadata }
func (f fakeTranslationProvider) complete(ctx context.Context, instruction, text string, n int) (string, string, error) {
	return f.run(ctx, instruction, text, n)
}

type fakeTranslationMessages struct {
	read func(context.Context, int64, int64, string) (string, string, error)
	save func(context.Context, int64, string, string) error
}

func (f fakeTranslationMessages) memberMessage(ctx context.Context, messageID, userID int64, target string) (memberMessage, error) {
	text, stored, err := f.read(ctx, messageID, userID, target)
	return memberMessage{text: text, stored: stored}, err
}
func (f fakeTranslationMessages) saveMessageTranslation(ctx context.Context, messageID int64, target, translated string, _ int64) error {
	return f.save(ctx, messageID, target, translated)
}
func (f fakeTranslationMessages) automaticTarget(context.Context, int64, int64) (bool, string, error) {
	return false, "", errors.New("automatic translation is not used by these cases")
}

type fakeTranslationCache struct {
	read  func(context.Context, string) (string, error)
	write func(context.Context, string, string, time.Duration) error
}

func (f fakeTranslationCache) get(ctx context.Context, key string) (string, error) {
	return f.read(ctx, key)
}
func (f fakeTranslationCache) set(ctx context.Context, key, value string, ttl time.Duration) error {
	return f.write(ctx, key, value, ttl)
}

func TestTranslationUseCaseOrdering(t *testing.T) {
	transient := errors.New("fixture unavailable")
	for _, tt := range []struct {
		name                      string
		readErr, providerErr      error
		stored, cached, wantCache string
		wantErr                   error
		configured                bool
		order                     []string
	}{
		{name: "membership precedes all cache reads", readErr: transient, wantErr: errMessageNotFound, configured: true, order: []string{"member"}},
		{name: "thread cache survives missing provider config", stored: "already saved", wantCache: "thread", order: []string{"member"}},
		{name: "unconfigured provider precedes Redis lookup", wantErr: errTranslationNotConfigured, order: []string{"member"}},
		{name: "Redis hit backfills thread even if storage fails", cached: "cache value", wantCache: "hit", configured: true, order: []string{"member", "cache read", "save"}},
		{name: "cache miss uses stored source and persists translated data", wantCache: "miss", configured: true, order: []string{"member", "cache read", "provider", "cache write", "save"}},
		{name: "provider failure changes no caches", providerErr: transient, wantErr: errTranslationProvider, configured: true, order: []string{"member", "cache read", "provider"}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			var trace []string
			p := translationProviderInfo{name: "provider", model: "model", style: "auto", configured: tt.configured}
			key := p.cacheKey(" database text ", "vi")
			uc := translationUseCase{
				provider: fakeTranslationProvider{metadata: p, run: func(callCtx context.Context, instruction, text string, tokens int) (string, string, error) {
					trace = append(trace, "provider")
					if callCtx != ctx || text != " database text " || tokens != 700 || !strings.Contains(instruction, "Vietnamese") {
						t.Fatalf("unexpected provider input: %q, %d, %q", text, tokens, instruction)
					}
					return "fresh value", "responses", tt.providerErr
				}},
				messages: fakeTranslationMessages{
					read: func(callCtx context.Context, messageID, userID int64, target string) (string, string, error) {
						trace = append(trace, "member")
						if callCtx != ctx || messageID != 8 || userID != 42 || target != "vi" {
							t.Fatalf("unexpected scoped lookup: %d %d %q", messageID, userID, target)
						}
						return " database text ", tt.stored, tt.readErr
					},
					save: func(callCtx context.Context, messageID int64, target string, value string) error {
						trace = append(trace, "save")
						want := "fresh value"
						if tt.cached != "" {
							want = tt.cached
						}
						if callCtx != ctx || messageID != 8 || target != "vi" || value != want {
							t.Fatalf("unexpected save: %d %q %q", messageID, target, value)
						}
						return transient
					},
				},
				cache: fakeTranslationCache{
					read: func(callCtx context.Context, got string) (string, error) {
						trace = append(trace, "cache read")
						if callCtx != ctx || got != key {
							t.Fatalf("cache read %q, want %q", got, key)
						}
						if tt.cached == "" {
							return "", transient
						}
						return tt.cached, nil
					},
					write: func(callCtx context.Context, got, value string, ttl time.Duration) error {
						trace = append(trace, "cache write")
						if callCtx != ctx || got != key || value != "fresh value" || ttl != 24*time.Hour {
							t.Fatalf("unexpected cache write: %q, %q, %v", got, value, ttl)
						}
						return transient
					},
				},
			}
			got, err := uc.translate(ctx, 42, translateInput{Text: "ignored", Target: " VI ", MessageID: 8})
			if err != tt.wantErr || got.cache != tt.wantCache || !reflect.DeepEqual(trace, tt.order) {
				t.Fatalf("got %+v, %v, trace %v; want cache %q, %v, trace %v", got, err, trace, tt.wantCache, tt.wantErr, tt.order)
			}
			if err == nil {
				wantText := "fresh value"
				if tt.cached != "" {
					wantText = tt.cached
				}
				if tt.stored != "" {
					wantText = tt.stored
				}
				if got.text != wantText || got.provider != "provider" || got.model != "model" {
					t.Fatalf("result %+v, want text %q and provider/model metadata", got, wantText)
				}
			}
		})
	}
}
