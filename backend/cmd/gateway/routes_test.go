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
