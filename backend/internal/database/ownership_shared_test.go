package database

import (
	"fmt"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// These SQL reads run in Chat and Feed; both already declare these table
// dependencies. Keep the exception at file and access-mode granularity.
var classifiedSharedReads = map[string][]string{
	"database/mutual_friends.go": {"friend_connections r", "user_blocks r"},
}

type sourceTableUse struct{ table, mode string }

func sourceTableUses(src string, tables map[string]bool) map[sourceTableUse]bool {
	found := map[sourceTableUse]bool{}
	for _, match := range tableUseRe.FindAllStringSubmatch(src, -1) {
		if !tables[match[2]] {
			continue
		}
		mode := "r"
		switch strings.ToUpper(match[1]) {
		case "INTO", "UPDATE", "DELETE FROM":
			mode = "w"
		}
		found[sourceTableUse{match[2], mode}] = true
	}
	return found
}

func sharedSourceAccess(src string, tables map[string]bool) []string {
	var keys []string
	for use := range sourceTableUses(src, tables) {
		keys = append(keys, use.table+" "+use.mode)
	}
	sort.Strings(keys)
	return keys
}

func checkSharedSource(rel, src string, tables map[string]bool) error {
	for _, pkg := range sharedDataPackages {
		if strings.HasPrefix(rel, pkg+"/") {
			return nil // already scanned by the service ownership guard
		}
	}
	if rel == "devseed/devseed.go" {
		return nil // standalone synthetic seed CLI; imports checked separately
	}
	got := strings.Join(sharedSourceAccess(src, tables), ",")
	want := strings.Join(classifiedSharedReads[rel], ",")
	if got != want {
		return fmt.Errorf("%s: shared SQL access = [%s], declared = [%s]; attribute the dependency to its owner or review the explicit helper contract", rel, got, want)
	}
	return nil
}

func TestSharedSQLSourcesAreClassified(t *testing.T) {
	tables := knownTables(t)
	files, err := runtimeGoFiles("..")
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, file := range files {
		rel, err := filepath.Rel("..", file)
		if err != nil {
			t.Fatal(err)
		}
		rel = filepath.ToSlash(rel)
		src, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		seen[rel] = true
		if err := checkSharedSource(rel, string(src), tables); err != nil {
			t.Error(err)
		}
	}
	for rel := range classifiedSharedReads {
		if !seen[rel] {
			t.Errorf("classified helper %s no longer exists; remove its declaration", rel)
		}
	}
}

func TestSyntheticSeedIsNotImportedByRuntime(t *testing.T) {
	files, err := runtimeGoFiles("../..")
	if err != nil {
		t.Fatal(err)
	}
	for _, file := range files {
		rel, err := filepath.Rel("../..", file)
		if err != nil {
			t.Fatal(err)
		}
		rel = filepath.ToSlash(rel)
		if rel == "internal/devseed/seed/main.go" {
			continue // the explicitly standalone synthetic seed CLI
		}
		parsed, err := parser.ParseFile(token.NewFileSet(), file, nil, parser.ImportsOnly)
		if err != nil {
			t.Fatal(err)
		}
		for _, imp := range parsed.Imports {
			path, err := strconv.Unquote(imp.Path.Value)
			if err != nil {
				t.Fatal(err)
			}
			if path == "chatnet/internal/devseed" {
				t.Errorf("%s imports the standalone synthetic seed helper", rel)
			}
		}
	}
}

func TestSharedSQLClassificationRejectsUnrecordedAccess(t *testing.T) {
	tables := map[string]bool{"friend_connections": true, "user_blocks": true, "users": true}
	const baseline = "SELECT * FROM friend_connections JOIN user_blocks ON true"
	tests := []struct {
		name, path, sql string
		wantError       bool
	}{
		{"known read helper", "database/mutual_friends.go", baseline, false},
		{"new write", "database/mutual_friends.go", baseline + "; UPDATE user_blocks SET x=1", true},
		{"new read", "database/mutual_friends.go", baseline + "; SELECT * FROM users", true},
		{"stale read", "database/mutual_friends.go", "SELECT * FROM friend_connections", true},
		{"unregistered nested helper", "travel/store/repository.go", baseline, true},
		{"new seed helper", "devseed/extra.go", baseline, true},
		{"no SQL", "travel/domain.go", "package travel", false},
		{"existing shared owner scanner", "authx/nested/session.go", baseline, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := checkSharedSource(tt.path, tt.sql, tables)
			if (err != nil) != tt.wantError {
				t.Fatalf("error = %v; want error = %v", err, tt.wantError)
			}
		})
	}
}
