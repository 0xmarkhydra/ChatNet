package database

import (
	"crypto/sha256"
	"encoding/hex"
	"os"
	"regexp"
	"strings"
	"testing"
)

func TestMigrationManifestMatchesStartupOrderAndFiles(t *testing.T) {
	embedPattern := regexp.MustCompile(`//go:embed ([^\s]+)\s*\nvar (\w+) string`)
	execPattern := regexp.MustCompile(`tx\.Exec\(ctx, (\w+)\)`)
	lanes := []struct{ name, file string }{{"shared", "migrate.go"}, {"scheduled", "scheduled_messages.go"}}
	paths := map[string]string{}
	sources := map[string]string{}
	for _, lane := range lanes {
		b, err := os.ReadFile(lane.file)
		if err != nil {
			t.Fatal(err)
		}
		sources[lane.name] = string(b)
		for _, m := range embedPattern.FindAllStringSubmatch(string(b), -1) {
			paths[m[2]] = m[1]
		}
	}
	var expected []MigrationEntry
	seen := map[string]bool{}
	for _, lane := range lanes {
		ordinal := 0
		for _, m := range execPattern.FindAllStringSubmatch(sources[lane.name], -1) {
			if m[1] == "migrationLockTimeoutSQL" {
				continue
			}
			path, ok := paths[m[1]]
			if !ok {
				t.Fatalf("unmapped SQL %s", m[1])
			}
			b, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			sum := sha256.Sum256([]byte(strings.ReplaceAll(string(b), "\r\n", "\n")))
			ordinal++
			expected = append(expected, MigrationEntry{Lane: lane.name, Ordinal: ordinal, Path: path, SHA256: hex.EncodeToString(sum[:])})
			seen[path] = true
		}
	}
	manifest := MigrationManifest()
	if len(manifest) != len(expected) || len(seen) != len(paths) {
		t.Fatalf("registry inventory differs: entries=%d want=%d paths=%d embeds=%d", len(manifest), len(expected), len(seen), len(paths))
	}
	for i, want := range expected {
		if manifest[i] != want {
			t.Fatalf("occurrence %d got %+v want %+v", i, manifest[i], want)
		}
	}
	// Caller mutation cannot alter the next manifest.
	manifest[0].Path = "not-a-migration"
	if MigrationManifest()[0] != expected[0] {
		t.Fatal("manifest aliases mutable result")
	}
}

func TestMigrationManifestPreservesScheduledRepeats(t *testing.T) {
	want := []string{"migrations/019_scheduled_messages.sql", "migrations/059_silent_messages.sql", "migrations/060_expiring_messages.sql"}
	manifest := MigrationManifest()
	shared := map[string]string{}
	var scheduled []MigrationEntry
	for _, entry := range manifest {
		if entry.Lane == "shared" {
			shared[entry.Path] = entry.SHA256
		} else if entry.Lane == "scheduled" {
			scheduled = append(scheduled, entry)
		}
	}
	if len(scheduled) != len(want) {
		t.Fatalf("scheduled occurrences %d", len(scheduled))
	}
	for i, path := range want {
		if scheduled[i].Path != path || scheduled[i].Ordinal != i+1 {
			t.Fatalf("scheduled occurrence %d: %+v", i, scheduled[i])
		}
		if i > 0 && shared[path] != scheduled[i].SHA256 {
			t.Fatalf("repeat digest differs for %s", path)
		}
	}
}
