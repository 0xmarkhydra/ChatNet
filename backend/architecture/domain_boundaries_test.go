package architecture

import (
	"fmt"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// These packages hold pure business rules, not HTTP, storage, or service
// adapters. New dependencies are reviewed explicitly rather than letting
// infrastructure creep back into the domain. Adapters belong outside these
// package roots, with their own ownership and tests.
var pureDomainImports = map[string]bool{
	"cmp":          true,
	"errors":       true,
	"math":         true,
	"math/big":     true,
	"math/bits":    true,
	"slices":       true,
	"sort":         true,
	"strconv":      true,
	"strings":      true,
	"time":         true,
	"unicode":      true,
	"unicode/utf8": true,
}

func checkPureDomainImports(filename string, source any) error {
	file, err := parser.ParseFile(token.NewFileSet(), filename, source, parser.ImportsOnly)
	if err != nil {
		return err
	}
	for _, imp := range file.Imports {
		path, err := strconv.Unquote(imp.Path.Value)
		if err != nil {
			return err
		}
		if !pureDomainImports[path] {
			return fmt.Errorf("%s: domain dependency %q requires explicit review; keep infrastructure outside business rules", filename, path)
		}
	}
	return nil
}

func TestPureDomainPackagesHaveNoInfrastructureImports(t *testing.T) {
	for _, module := range []struct{ service, domain string }{
		{"feed", "marketplace"}, {"feed", "travel"}, {"chat", "profile"}, {"chat", "contacts"},
	} {
		t.Run(module.service+"/"+module.domain, func(t *testing.T) {
			dir := filepath.Join("..", "cmd", module.service, "internal", module.domain)
			entries, err := os.ReadDir(dir)
			if err != nil {
				t.Fatal(err)
			}
			count := 0
			for _, entry := range entries {
				if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".go") || strings.HasSuffix(entry.Name(), "_test.go") {
					continue
				}
				count++
				if err := checkPureDomainImports(filepath.Join(dir, entry.Name()), nil); err != nil {
					t.Error(err)
				}
			}
			if count == 0 {
				t.Fatal("domain package has no production Go sources")
			}
		})
	}
}

func TestPureDomainImportGuard(t *testing.T) {
	for _, tc := range []struct {
		name, source string
		wantError    bool
	}{
		{"pure calculation", "package fixture; import (\"math/big\"; \"sort\")", false},
		{"no dependencies", "package fixture", false},
		{"HTTP", "package fixture; import \"net/http\"", true},
		{"database", "package fixture; import store \"database/sql\"", true},
		{"shared infrastructure", "package fixture; import \"chatnet/internal/database\"", true},
		{"cross-domain dependency", "package fixture; import \"chatnet/cmd/feed/internal/travel\"", true},
		{"unreviewed package", "package fixture; import \"encoding/json\"", true},
		{"invalid source", "package fixture; import", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if err := checkPureDomainImports("fixture.go", tc.source); (err != nil) != tc.wantError {
				t.Fatalf("error=%v, want error=%v", err, tc.wantError)
			}
		})
	}
}
