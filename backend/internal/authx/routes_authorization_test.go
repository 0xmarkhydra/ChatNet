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
					selector, ok := wrapper.Fun.(*ast.SelectorExpr)
					if !ok || selector.Sel.Name != "CachedSessionMiddleware" {
						t.Errorf("%s has no cached session middleware", pattern)
						return true
					}
					packageName, ok := selector.X.(*ast.Ident)
					if !ok || packageName.Name != "authx" {
						t.Errorf("%s uses unexpected middleware", pattern)
						return true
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
