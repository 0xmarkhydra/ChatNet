package onesignalx

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// Discover literal keys and argument counts at production call sites.
func TestPushCatalogCallSites(t *testing.T) {
	placeholders := regexp.MustCompile(`\{[0-9]+\}`)
	dynamic := map[string]bool{"calls.go": true, "message_send.go": true, "event_notifications.go": true, "market_order_notifications.go": true, "mentions.go": true, "travel_notifications.go": true}
	count := 0
	err := filepath.WalkDir("../../cmd", func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return nil
		}
		fset := token.NewFileSet()
		f, err := parser.ParseFile(fset, path, nil, 0)
		if err != nil {
			return err
		}
		ast.Inspect(f, func(n ast.Node) bool {
			lit, ok := n.(*ast.CompositeLit)
			if !ok {
				return true
			}
			var key, args ast.Expr
			for _, e := range lit.Elts {
				kv, ok := e.(*ast.KeyValueExpr)
				if !ok {
					continue
				}
				id, ok := kv.Key.(*ast.Ident)
				if !ok {
					continue
				}
				switch id.Name {
				case "MessageKey":
					key = kv.Value
				case "Args":
					args = kv.Value
				}
			}
			if key == nil {
				return true
			}
			count++
			pos := fset.Position(key.Pos())
			b, ok := key.(*ast.BasicLit)
			if !ok {
				if !dynamic[filepath.Base(path)] {
					t.Errorf("%s: review new dynamic MessageKey", pos)
				}
				return true
			}
			name, err := strconv.Unquote(b.Value)
			if err != nil {
				t.Errorf("%s: invalid key", pos)
				return true
			}
			variants, ok := pushText[name]
			if !ok {
				t.Errorf("%s: missing key %s", pos, name)
				return true
			}
			argc := 0
			if args != nil {
				a, ok := args.(*ast.CompositeLit)
				if !ok {
					t.Errorf("%s: review dynamic args", pos)
					return true
				}
				argc = len(a.Elts)
			}
			for i, v := range variants {
				if strings.TrimSpace(v) == "" {
					t.Errorf("%s: empty %s %s", pos, name, pushLocales[i])
				}
				seen := map[string]bool{}
				for _, p := range placeholders.FindAllString(v, -1) {
					seen[p] = true
				}
				if len(seen) != argc {
					t.Errorf("%s: %s %s expects %d args, got %d", pos, name, pushLocales[i], len(seen), argc)
				}
				for j := 0; j < argc; j++ {
					if !seen["{"+strconv.Itoa(j)+"}"] {
						t.Errorf("%s: missing placeholder %d in %s", pos, j, pushLocales[i])
					}
				}
			}
			return true
		})
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if count == 0 {
		t.Fatal("no MessageKey call sites found")
	}
	t.Logf("reviewed %d MessageKey call sites", count)
}
