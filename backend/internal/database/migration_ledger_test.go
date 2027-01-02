package database

import (
	"encoding/json"
	"os"
	"testing"
)

func TestMigrationManifestPinnedV1(t *testing.T) {
	raw, err := os.ReadFile("testdata/migration_manifest_v1.json")
	if err != nil {
		t.Fatal(err)
	}
	var pinned []MigrationEntry
	if err := json.Unmarshal(raw, &pinned); err != nil {
		t.Fatal(err)
	}
	if len(pinned) != 117 {
		t.Fatalf("unexpected pinned occurrence count: %d", len(pinned))
	}
	if err := compareFixtureHistory(MigrationManifest(), pinned); err != nil {
		t.Fatal(err)
	}
}

func TestCompareFixtureHistory(t *testing.T) {
	expected := MigrationManifest()
	for _, tc := range []struct {
		name   string
		change func([]MigrationEntry) []MigrationEntry
	}{
		{"missing", func(a []MigrationEntry) []MigrationEntry { return a[:len(a)-1] }},
		{"empty", func(a []MigrationEntry) []MigrationEntry { return nil }},
		{"extra", func(a []MigrationEntry) []MigrationEntry { return append(a, a[0]) }},
		{"wrong lane", func(a []MigrationEntry) []MigrationEntry { a[0].Lane = "other"; return a }},
		{"wrong ordinal", func(a []MigrationEntry) []MigrationEntry { a[0].Ordinal++; return a }},
		{"wrong path", func(a []MigrationEntry) []MigrationEntry { a[0].Path = "different.sql"; return a }},
		{"wrong hash", func(a []MigrationEntry) []MigrationEntry { a[0].SHA256 = "wrong"; return a }},
		{"reordered", func(a []MigrationEntry) []MigrationEntry { a[0], a[1] = a[1], a[0]; return a }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if compareFixtureHistory(tc.change(MigrationManifest()), expected) == nil {
				t.Fatal("accepted mismatched history")
			}
		})
	}
	if err := compareFixtureHistory(MigrationManifest(), expected); err != nil {
		t.Fatal(err)
	}
}
