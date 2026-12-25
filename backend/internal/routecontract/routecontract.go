// Package routecontract lists the HTTP routes a service registers by reading
// its Go source, so tests can check every route instead of a hand-kept list.
package routecontract

import (
	"go/ast"
	"go/parser"
	"go/token"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// Route is one "METHOD /path" pattern as given to http.ServeMux.
type Route struct {
	Method string
	Path   string
}

func (r Route) String() string { return r.Method + " " + r.Path }

var (
	patternRe  = regexp.MustCompile(`^(GET|POST|PUT|PATCH|DELETE) (/\S*)$`)
	methodRe   = regexp.MustCompile(`^(GET|POST|PUT|PATCH|DELETE)$`)
	wildcardRe = regexp.MustCompile(`\{[^}]+\}`)
)

// SamplePath fills every {wildcard} with "1" so the path matches its pattern.
func (r Route) SamplePath() string {
	p := strings.TrimSuffix(r.Path, "{$}")
	return wildcardRe.ReplaceAllString(p, "1")
}

// Parse reads the non-test Go files in dir and returns every route pattern
// found in string constants: "METHOD /path" literals (also when built from
// string constants with +) and (method, path) argument pairs passed to
// registration helpers.
func Parse(dir string) ([]Route, error) {
	fset := token.NewFileSet()
	pkgs, err := parser.ParseDir(fset, dir, func(fi os.FileInfo) bool {
		return !strings.HasSuffix(fi.Name(), "_test.go")
	}, 0)
	if err != nil {
		return nil, err
	}
	seen := map[Route]bool{}
	for _, pkg := range pkgs {
		consts := stringConsts(pkg)
		for _, file := range pkg.Files {
			ast.Inspect(file, func(n ast.Node) bool {
				switch n := n.(type) {
				case *ast.CallExpr:
					for i := 0; i+1 < len(n.Args); i++ {
						m, okM := eval(n.Args[i], consts)
						p, okP := eval(n.Args[i+1], consts)
						if okM && okP && methodRe.MatchString(m) && strings.HasPrefix(p, "/") {
							seen[Route{m, p}] = true
						}
					}
				case *ast.BinaryExpr, *ast.BasicLit:
					// Only whole expressions count: the "POST /x/" + action
					// prefix of a dynamic pattern is not a route of its own.
					if s, ok := eval(n.(ast.Expr), consts); ok {
						if m := patternRe.FindStringSubmatch(s); m != nil {
							seen[Route{m[1], m[2]}] = true
						}
					}
					return false
				}
				return true
			})
		}
	}
	out := make([]Route, 0, len(seen))
	for r := range seen {
		out = append(out, r)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].String() < out[j].String() })
	return out, nil
}

// stringConsts collects every string constant declared anywhere in pkg.
func stringConsts(pkg *ast.Package) map[string]string {
	consts := map[string]string{}
	type unresolvedConst struct {
		name string
		expr ast.Expr
	}
	var pending []unresolvedConst
	files := make([]string, 0, len(pkg.Files))
	for name := range pkg.Files {
		files = append(files, name)
	}
	sort.Strings(files)
	for _, name := range files {
		file := pkg.Files[name]
		ast.Inspect(file, func(n ast.Node) bool {
			decl, ok := n.(*ast.GenDecl)
			if !ok || decl.Tok != token.CONST {
				return true
			}
			for _, spec := range decl.Specs {
				vs := spec.(*ast.ValueSpec)
				for i, name := range vs.Names {
					if i < len(vs.Values) {
						if s, ok := eval(vs.Values[i], consts); ok {
							consts[name.Name] = s
						} else {
							pending = append(pending, unresolvedConst{name.Name, vs.Values[i]})
						}
					}
				}
			}
			return true
		})
	}
	// Go constants can refer to declarations later in the same or another file.
	// Stop when a pass resolves nothing (unknown or cyclic expressions are not routes).
	for len(pending) > 0 {
		next := pending[:0]
		for _, binding := range pending {
			if _, exists := consts[binding.name]; exists {
				continue
			}
			if value, ok := eval(binding.expr, consts); ok {
				consts[binding.name] = value
			} else {
				next = append(next, binding)
			}
		}
		if len(next) == len(pending) {
			break
		}
		pending = next
	}
	return consts
}

func eval(e ast.Expr, consts map[string]string) (string, bool) {
	switch e := e.(type) {
	case *ast.BasicLit:
		if e.Kind != token.STRING {
			return "", false
		}
		s, err := strconv.Unquote(e.Value)
		return s, err == nil
	case *ast.Ident:
		s, ok := consts[e.Name]
		return s, ok
	case *ast.ParenExpr:
		return eval(e.X, consts)
	case *ast.BinaryExpr:
		if e.Op != token.ADD {
			return "", false
		}
		l, okL := eval(e.X, consts)
		r, okR := eval(e.Y, consts)
		return l + r, okL && okR
	}
	return "", false
}

// Access says how a route without a session cookie or bearer token behaves.
type Access int

const (
	// Session routes must answer 401 to a missing, malformed or forged token.
	Session Access = iota
	// OwnCredential routes check a credential of their own (refresh token,
	// signed ticket, WebSocket handshake) and must not succeed without it.
	OwnCredential
	// Open routes are intentionally public (health checks, public assets).
	Open
	// Unmounted routes are drafted in source but deliberately not registered
	// yet. They must answer 404, so mounting one forces a contract update.
	Unmounted
)

// Exception documents one route that is not a plain session route.
type Exception struct {
	Access Access
	Reason string
}

// Bearer tokens a test sends to prove a session route rejects them.
type Bearer struct {
	Name  string
	Value string
}

// Check sends every route a request without credentials and with each bad
// bearer token, and fails on any route that lets it through. Every exception
// must name a route that still exists.
func Check(t testing.TB, h http.Handler, routes []Route, exceptions map[string]Exception, bad []Bearer) {
	t.Helper()
	if len(routes) == 0 {
		t.Fatal("no routes found in source")
	}
	known := map[string]bool{}
	for _, r := range routes {
		known[r.String()] = true
	}
	for pattern := range exceptions {
		if !known[pattern] {
			t.Errorf("exception %q names a route that is no longer registered", pattern)
		}
	}
	for _, r := range routes {
		exc, hasExc := exceptions[r.String()]
		switch {
		case !hasExc:
			for _, b := range append([]Bearer{{Name: "none"}}, bad...) {
				if code := serve(h, r, b.Value); code != http.StatusUnauthorized {
					t.Errorf("%s with %s token = %d, want 401", r, b.Name, code)
				}
			}
		case exc.Access == OwnCredential:
			if code := serve(h, r, ""); code < 300 && code != 0 {
				t.Errorf("%s without its credential = %d, want a rejection (%s)", r, code, exc.Reason)
			}
		case exc.Access == Unmounted:
			if code := serve(h, r, ""); code != http.StatusNotFound {
				t.Errorf("%s = %d, want 404 while it is not mounted (%s)", r, code, exc.Reason)
			}
		}
	}
}

// serve returns the status code, or 0 if the handler panicked (for example on
// a nil database), which still means the request was not served.
func serve(h http.Handler, r Route, bearer string) (code int) {
	defer func() {
		if recover() != nil {
			code = 0
		}
	}()
	req := httptest.NewRequest(r.Method, r.SamplePath(), nil)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Code
}
