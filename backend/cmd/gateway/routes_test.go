package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Check that registered service methods are represented in gateway preflight.
func TestCORSAllowsServiceMethods(t *testing.T) {
	request := httptest.NewRequest(http.MethodOptions, "/api/posts/1", nil)
	request.Header.Set("Origin", "https://chat.example.com")
	request.Header.Set("Access-Control-Request-Method", http.MethodPatch)
	response := httptest.NewRecorder()
	cors(http.NotFoundHandler()).ServeHTTP(response, request)
	if response.Code != http.StatusNoContent {
		t.Fatalf("preflight: %d", response.Code)
	}
	allowed := map[string]bool{}
	for _, method := range strings.Split(response.Header().Get("Access-Control-Allow-Methods"), ",") {
		allowed[strings.TrimSpace(method)] = true
	}

	// Route registration uses literal verbs, separate method/path arguments
	// and literal method ranges (travel expenses). Check all of these.
	verb := regexp.MustCompile(`"(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|CONNECT|TRACE)(?: /api/| "|")`)
	seen := map[string]bool{}
	for _, service := range []string{"auth", "chat", "feed", "translate", "call"} {
		files, err := filepath.Glob(filepath.Join("..", service, "*.go"))
		if err != nil {
			t.Fatal(err)
		}
		for _, file := range files {
			if strings.HasSuffix(file, "_test.go") {
				continue
			}
			code, err := os.ReadFile(file)
			if err != nil {
				t.Fatal(err)
			}
			for _, match := range verb.FindAllStringSubmatch(string(code), -1) {
				seen[match[1]] = true
				if !allowed[match[1]] {
					t.Errorf("%s: CORS omits %s", file, match[1])
				}
			}
		}
	}
	for _, method := range []string{"GET", "POST", "PUT", "PATCH", "DELETE"} {
		if !seen[method] {
			t.Errorf("route scan did not find %s", method)
		}
	}
}

// A service route that the gateway does not forward works in service tests but
// never reaches the app. Match every service route against the gateway patterns.
func TestGatewayForwardsServiceRoutes(t *testing.T) {
	source, err := os.ReadFile("main.go")
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	owner := map[string]string{}
	for _, m := range regexp.MustCompile(`mux\.Handle\("([^"]+)", (\w+)Proxy\)`).FindAllStringSubmatch(string(source), -1) {
		mux.Handle(m[1], http.NotFoundHandler())
		owner[m[1]] = m[2]
	}
	route := regexp.MustCompile(`"(GET|POST|PUT|PATCH|DELETE) (/api/[^"]+)"`)
	wildcard := regexp.MustCompile(`\{[^}]+\}`)
	for _, service := range []string{"auth", "chat", "feed", "translate", "call"} {
		files, err := filepath.Glob(filepath.Join("..", service, "*.go"))
		if err != nil {
			t.Fatal(err)
		}
		count := 0
		for _, file := range files {
			if strings.HasSuffix(file, "_test.go") {
				continue
			}
			code, err := os.ReadFile(file)
			if err != nil {
				t.Fatal(err)
			}
			for _, m := range route.FindAllStringSubmatch(string(code), -1) {
				count++
				path := wildcard.ReplaceAllString(m[2], "1")
				_, pattern := mux.Handler(httptest.NewRequest(m[1], path, nil))
				if owner[pattern] != service {
					t.Errorf("%s %s: gateway sends it to %q, want %q", m[1], m[2], owner[pattern], service)
				}
			}
		}
		if count == 0 {
			t.Errorf("no routes found for %s", service)
		}
	}
}
