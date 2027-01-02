package main

import (
	"context"
	"strings"
	"testing"
)

func TestValidateFixtureURL(t *testing.T) {
	for _, tc := range []struct {
		name, dsn string
		want      bool
	}{
		{"local test", "postgres://fixture:example@127.0.0.1:5432/test_d?sslmode=disable", true},
		{"local no option", "postgresql://fixture@127.0.0.1:55432/test_upgrade", true},
		{"blank", "", false},
		{"default database", "postgres://fixture@127.0.0.1:5432/postgres", false},
		{"non-test database", "postgres://fixture@127.0.0.1:5432/chatnet", false},
		{"empty test suffix", "postgres://fixture@127.0.0.1:5432/test_", false},
		{"non-loopback", "postgres://fixture@example.invalid:5432/test_d", false},
		{"implicit port", "postgres://fixture@127.0.0.1/test_d", false},
		{"port overflow", "postgres://fixture@127.0.0.1:65536/test_d", false},
		{"implicit user", "postgres://127.0.0.1:5432/test_d", false},
		{"override", "postgres://fixture@127.0.0.1:5432/test_d?dbname=chatnet", false},
		{"duplicate option", "postgres://fixture@127.0.0.1:5432/test_d?sslmode=disable&sslmode=require", false},
		{"invalid URL", "postgres://fixture:fixture-only-secret@%%/test_d", false},
		{"fragment", "postgres://fixture@127.0.0.1:5432/test_d#anything", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			err := validateFixtureURL(tc.dsn)
			if (err == nil) != tc.want {
				t.Fatalf("valid=%t want=%t", err == nil, tc.want)
			}
			if err != nil && strings.Contains(err.Error(), "fixture-only-secret") {
				t.Fatal("secret leaked from validation")
			}
		})
	}
}

func TestFixtureConfigRejectsInheritedOptions(t *testing.T) {
	dsn := "postgres://fixture:example@127.0.0.1:5432/test_d?sslmode=disable"
	for _, name := range []string{"PGSERVICE", "PGSERVICEFILE", "PGOPTIONS", "PGAPPNAME"} {
		t.Setenv(name, "unexpected")
		if _, err := fixtureConfig(dsn); err == nil {
			t.Fatalf("accepted inherited option %s", name)
		}
		t.Setenv(name, "")
	}
	cfg, err := fixtureConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if cfg.ConnConfig.Database != "test_d" || cfg.ConnConfig.User != "fixture" || cfg.ConnConfig.Port != 5432 {
		t.Fatal("resolved fixture target differs")
	}
}

func TestVerifyVersionedFixtureRequiresExplicitConfig(t *testing.T) {
	t.Setenv("CHATNET_TEST_DATABASE_URL", "")
	if err := run(context.Background(), []string{"verify-versioned-fixture"}); err == nil || !strings.Contains(err.Error(), "explicit disposable loopback test database URL required") {
		t.Fatalf("unexpected verification error: %v", err)
	}
}
