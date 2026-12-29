package authx

import (
	"go/ast"
	"go/parser"
	"go/token"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// Check the actual route registrations and exercise their session middleware.
// Resource-level authorization still needs handler integration tests.
func TestRegisteredSessionRoutesRejectInvalidCredentials(t *testing.T) {
	exceptions := map[string]bool{
		"feed:GET /api/stories/{id}/media":            true, // Viewer-scoped signed media ticket; DB visibility checked per request.
		"chat:GET /api/media/chat/{id}":               true, // Signed media ticket.
		"chat:GET /api/users/{username}/avatar":       true, // Public profile asset.
		"chat:GET /api/users/{username}/cover":        true, // Public profile asset.
		"call:GET /api/calls/{id}/translation-stream": true, // WebSocket ticket.
		"call:GET /api/calls/interpretation/stream":   true, // WebSocket ticket.
	}
	parameters := regexp.MustCompile(`\{[^}]+\}`)
	for _, service := range []string{"chat", "feed", "call", "translate"} {
		t.Run(service, func(t *testing.T) {
			filename := filepath.Join("..", "..", "cmd", service, "main.go")
			file, err := parser.ParseFile(token.NewFileSet(), filename, nil, 0)
			if err != nil {
				t.Fatal(err)
			}
			rangeValues := map[string][]string{}
			ast.Inspect(file, func(node ast.Node) bool {
				loop, ok := node.(*ast.RangeStmt)
				if !ok {
					return true
				}
				name, ok := loop.Value.(*ast.Ident)
				values, literal := loop.X.(*ast.CompositeLit)
				if !ok || !literal {
					return true
				}
				for _, value := range values.Elts {
					if item, ok := value.(*ast.BasicLit); ok && item.Kind == token.STRING {
						if text, err := strconv.Unquote(item.Value); err == nil {
							rangeValues[name.Name] = append(rangeValues[name.Name], text)
						}
					}
				}
				return true
			})
			sessionHelpers := cachedSessionHelpers(file)
			count := 0
			ast.Inspect(file, func(node ast.Node) bool {
				call, ok := node.(*ast.CallExpr)
				if !ok || len(call.Args) != 2 {
					return true
				}
				method, ok := call.Fun.(*ast.SelectorExpr)
				if !ok || (method.Sel.Name != "Handle" && method.Sel.Name != "HandleFunc") {
					return true
				}
				receiver, ok := method.X.(*ast.Ident)
				if !ok || receiver.Name != "mux" {
					return true
				}
				patterns := registeredTestPatterns(call.Args[0], rangeValues)
				if len(patterns) == 0 {
					t.Error("route pattern must be a string literal or a literal range")
					return true
				}
				for _, pattern := range patterns {
					if !strings.Contains(pattern, " /api/") {
						continue
					}
					key := service + ":" + pattern
					if exceptions[key] {
						delete(exceptions, key)
						return true
					}
					wrapper, ok := call.Args[1].(*ast.CallExpr)
					if !ok {
						t.Errorf("%s has no session middleware", pattern)
						return true
					}
					if helper, ok := wrapper.Fun.(*ast.Ident); ok && sessionHelpers[helper.Name] {
						wrapper = nil
					}
					var selector *ast.SelectorExpr
					if wrapper != nil {
						selector, ok = wrapper.Fun.(*ast.SelectorExpr)
					}
					if wrapper == nil {
						// A local helper that only wraps authx.CachedSessionMiddleware.
					} else if !ok || selector.Sel.Name != "CachedSessionMiddleware" {
						t.Errorf("%s has no cached session middleware", pattern)
						return true
					}
					if selector != nil {
						packageName, ok := selector.X.(*ast.Ident)
						if !ok || packageName.Name != "authx" {
							t.Errorf("%s uses unexpected middleware", pattern)
							return true
						}
					}
					count++
					t.Run(pattern, func(t *testing.T) {
						mux := http.NewServeMux()
						mux.Handle(pattern, CachedSessionMiddleware("test-secret", nil, nil, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
							t.Error("protected handler reached without valid credentials")
							w.WriteHeader(http.StatusNoContent)
						})))
						parts := strings.SplitN(pattern, " ", 2)
						path := parameters.ReplaceAllString(parts[1], "1")
						for _, token := range []string{"", "invalid-token"} {
							request := httptest.NewRequest(parts[0], path, nil)
							if token != "" {
								request.Header.Set("Authorization", "Bearer "+token)
							}
							response := httptest.NewRecorder()
							mux.ServeHTTP(response, request)
							if response.Code != http.StatusUnauthorized {
								t.Errorf("credential present=%t: got %d, want 401", token != "", response.Code)
							}
						}
					})
				}
				return true
			})
			if count == 0 {
				t.Fatal("no protected routes found")
			}
		})
	}
	if len(exceptions) != 0 {
		t.Errorf("review removed or renamed route exceptions: %v", exceptions)
	}
}

// cachedSessionHelpers finds local helpers such as
//
//	session := func(h http.HandlerFunc) http.Handler {
//		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
//	}
//
// whose whole body returns authx.CachedSessionMiddleware wrapping the handler.
func cachedSessionHelpers(file *ast.File) map[string]bool {
	helpers := map[string]bool{}
	ast.Inspect(file, func(node ast.Node) bool {
		assign, ok := node.(*ast.AssignStmt)
		if !ok || len(assign.Lhs) != 1 || len(assign.Rhs) != 1 {
			return true
		}
		name, ok := assign.Lhs[0].(*ast.Ident)
		literal, isFunc := assign.Rhs[0].(*ast.FuncLit)
		if !ok || !isFunc || len(literal.Type.Params.List) != 1 || len(literal.Type.Params.List[0].Names) != 1 || len(literal.Body.List) != 1 {
			return true
		}
		ret, ok := literal.Body.List[0].(*ast.ReturnStmt)
		if !ok || len(ret.Results) != 1 {
			return true
		}
		call, ok := ret.Results[0].(*ast.CallExpr)
		if !ok || len(call.Args) != 4 {
			return true
		}
		selector, ok := call.Fun.(*ast.SelectorExpr)
		pkg, pkgOK := selector.X.(*ast.Ident)
		handler, handlerOK := call.Args[3].(*ast.Ident)
		if ok && pkgOK && handlerOK && pkg.Name == "authx" && selector.Sel.Name == "CachedSessionMiddleware" &&
			handler.Name == literal.Type.Params.List[0].Names[0].Name {
			helpers[name.Name] = true
		}
		return true
	})
	// A helper may add a check of its own before a cached session helper,
	// as in session(s.requireX(h)): the session helper still runs first.
	ast.Inspect(file, func(node ast.Node) bool {
		assign, ok := node.(*ast.AssignStmt)
		if !ok || len(assign.Lhs) != 1 || len(assign.Rhs) != 1 {
			return true
		}
		name, ok := assign.Lhs[0].(*ast.Ident)
		literal, isFunc := assign.Rhs[0].(*ast.FuncLit)
		if !ok || !isFunc || len(literal.Type.Params.List) != 1 || len(literal.Type.Params.List[0].Names) != 1 || len(literal.Body.List) != 1 {
			return true
		}
		ret, ok := literal.Body.List[0].(*ast.ReturnStmt)
		if !ok || len(ret.Results) != 1 {
			return true
		}
		outer, ok := ret.Results[0].(*ast.CallExpr)
		if !ok || len(outer.Args) != 1 {
			return true
		}
		helper, ok := outer.Fun.(*ast.Ident)
		inner, innerOK := outer.Args[0].(*ast.CallExpr)
		if !ok || !innerOK || !helpers[helper.Name] || len(inner.Args) != 1 {
			return true
		}
		if param, ok := inner.Args[0].(*ast.Ident); ok && param.Name == literal.Type.Params.List[0].Names[0].Name {
			helpers[name.Name] = true
		}
		return true
	})
	return helpers
}

func registeredTestPatterns(expr ast.Expr, values map[string][]string) []string {
	switch value := expr.(type) {
	case *ast.BasicLit:
		if value.Kind == token.STRING {
			if text, err := strconv.Unquote(value.Value); err == nil {
				return []string{text}
			}
		}
	case *ast.BinaryExpr:
		name, ok := value.Y.(*ast.Ident)
		if value.Op != token.ADD || !ok {
			return nil
		}
		var patterns []string
		for _, prefix := range registeredTestPatterns(value.X, values) {
			for _, suffix := range values[name.Name] {
				patterns = append(patterns, prefix+suffix)
			}
		}
		return patterns
	}
	return nil
}
