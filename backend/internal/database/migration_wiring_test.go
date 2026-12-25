package database

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Phase 7: a migration file that is not embedded, or embedded but never
// executed, is silently skipped at startup. Every file in migrations/ must be
// embedded into a variable that some migrate function passes to tx.Exec.
func TestEveryMigrationFileIsEmbeddedAndApplied(t *testing.T) {
	embedRe := regexp.MustCompile(`//go:embed (migrations/[^\s]+)\s*\nvar (\w+) string`)
	sources, _ := filepath.Glob("*.go")
	var code strings.Builder
	embedded := map[string]string{} // file -> variable
	for _, f := range sources {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		src, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		code.Write(src)
		for _, m := range embedRe.FindAllStringSubmatch(string(src), -1) {
			embedded[m[1]] = m[2]
		}
	}
	files, _ := filepath.Glob("migrations/*.sql")
	if len(files) == 0 {
		t.Fatal("no migrations found")
	}
	for _, f := range files {
		name := filepath.ToSlash(f)
		variable, ok := embedded[name]
		if !ok {
			t.Errorf("%s is not embedded, so it never runs", name)
			continue
		}
		if !regexp.MustCompile(`tx\.Exec\(ctx, ` + variable + `\)`).MatchString(code.String()) {
			t.Errorf("%s is embedded as %s but never executed", name, variable)
		}
	}
}
