package routecontract

import (
	"go/parser"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"

	"chatnet/internal/authx"
)

func TestParseRouteExpressions(t *testing.T) {
	dir := t.TempDir()
	files := map[string]string{
		"routes.go": `package fixture
const method="PATCH"
const base="/api/"
const id="{id}"
func routes(action string){
 register("GET /api/items/{id}")
 register("GET /api/items/{id}")
 register(method, base+"items/"+id)
 register(("POST "+base)+"items")
 register("DELETE /api/items/"+action)
 register("TRACE /api/skip")
 register("PUT", "not-a-path")
}`,
		"routes_test.go": `package fixture
func fake(){ register("GET /api/test-only") }`,
	}
	for name, src := range files {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(src), 0600); err != nil {
			t.Fatal(err)
		}
	}
	want := []Route{{"GET", "/api/items/{id}"}, {"PATCH", "/api/items/{id}"}, {"POST", "/api/items"}}
	got, err := Parse(dir)
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("got=%v err=%v want=%v", got, err, want)
	}
	if err := os.WriteFile(filepath.Join(dir, "broken.go"), []byte("package fixture\nfunc broken("), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := Parse(dir); err == nil {
		t.Fatal("invalid Go source accepted")
	}
}

func TestRouteSamplePathAndCredentialChecks(t *testing.T) {
	for _, tc := range []struct {
		r    Route
		want string
	}{{Route{"GET", "/api/users/{id}/files/{file}"}, "/api/users/1/files/1"}, {Route{"GET", "/api/static/{path...}"}, "/api/static/1"}, {Route{"GET", "/exact/{$}"}, "/exact/"}, {Route{"GET", "/plain"}, "/plain"}} {
		if got := tc.r.SamplePath(); got != tc.want {
			t.Fatalf("%s sample=%q want=%q", tc.r, got, tc.want)
		}
	}
	secret := "fixture-contract-only"
	bad := BadBearers(t, secret)
	for _, b := range bad {
		if _, err := authx.Parse(secret, b.Value); err == nil {
			t.Fatalf("bad bearer accepted: %s", b.Name)
		}
	}
	orphan := OrphanBearer(t, secret)
	c, err := authx.Parse(secret, orphan.Value)
	if err != nil || c.UserID != 1 || c.SessionID == "" {
		t.Fatal("orphan token is not structurally valid")
	}
	mux := http.NewServeMux()
	var seen []string
	mux.HandleFunc("GET /session/{id}", func(w http.ResponseWriter, r *http.Request) {
		seen = append(seen, r.Header.Get("Authorization"))
		w.WriteHeader(http.StatusUnauthorized)
	})
	mux.HandleFunc("GET /own", func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusForbidden) })
	mux.HandleFunc("GET /open", func(w http.ResponseWriter, _ *http.Request) { t.Fatal("open exception should not be probed by Check") })
	routes := []Route{{"GET", "/session/{id}"}, {"GET", "/own"}, {"GET", "/open"}, {"GET", "/unmounted"}}
	exceptions := map[string]Exception{"GET /own": {OwnCredential, "fixture credential"}, "GET /open": {Open, "fixture open"}, "GET /unmounted": {Unmounted, "fixture draft"}}
	Check(t, mux, routes, exceptions, bad)
	if len(seen) != 1+len(bad) || seen[0] != "" {
		t.Fatalf("wrong credential probe count %d", len(seen))
	}
	for _, v := range seen[1:] {
		if !strings.HasPrefix(v, "Bearer ") {
			t.Fatal("bearer header missing")
		}
	}
	if got := serve(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { panic("fixture panic") }), Route{"GET", "/"}, ""); got != 0 {
		t.Fatalf("panic code=%d", got)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/unmounted", nil))
	if rec.Code != 404 {
		t.Fatal("unmounted route changed")
	}
}

func TestRouteContractIntegrationFixture(t *testing.T) {
	db, rdb := Integration(t)
	if db == nil || rdb == nil {
		t.Fatal("missing test fixture")
	}
}

func TestParseForwardConstantChains(t *testing.T) {
	dir := t.TempDir()
	const src = `package fixture
const route = "GET " + base
const base = prefix + "/items"
const prefix = "/api"
func mount(){ register(route) }
`
	if err := os.WriteFile(filepath.Join(dir, "routes.go"), []byte(src), 0600); err != nil {
		t.Fatal(err)
	}
	got, err := Parse(dir)
	want := []Route{{"GET", "/api/items"}}
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("forward constant chain: got %v err=%v want=%v", got, err, want)
	}
}

func TestParseCrossFileAndUnresolvedConstants(t *testing.T) {
	dir := t.TempDir()
	for name, src := range map[string]string{
		"a.go": `package fixture
const route = "GET " + base
const unknownRoute = "POST " + nonexistent
const cycleA = cycleB
const cycleB = cycleA
func mount(){ register(route) }`,
		"z.go": `package fixture
const base = prefix + "/items"
const prefix = "/api"`,
	} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(src), 0600); err != nil {
			t.Fatal(err)
		}
	}
	for range 10 {
		got, err := Parse(dir)
		if err != nil || !reflect.DeepEqual(got, []Route{{"GET", "/api/items"}}) {
			t.Fatalf("got=%v err=%v", got, err)
		}
	}
}

func FuzzRouteConstantEvaluation(f *testing.F) {
	f.Add("GET ", "/api/items/{id}", "/trailing")
	f.Add("POST ", "/旅行/✓", "/\x00")
	f.Add("", "", "")
	f.Fuzz(func(t *testing.T, a, b, c string) {
		if len(a)+len(b)+len(c) > 4096 {
			return
		}
		expr, err := parser.ParseExpr("(" + strconv.Quote(a) + " + middle) + " + strconv.Quote(c))
		if err != nil {
			t.Fatal(err)
		}
		got, ok := eval(expr, map[string]string{"middle": b})
		if !ok || got != a+b+c {
			t.Fatal("constant expression mismatch")
		}
		if _, ok := eval(expr, nil); ok {
			t.Fatal("unresolved expression accepted")
		}
	})
}
