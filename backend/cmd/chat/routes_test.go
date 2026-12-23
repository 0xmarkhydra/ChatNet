package main

import (
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// The service panics at startup when two patterns overlap, and tests that build
// their own small mux cannot see that. Register every pattern on one mux.
func TestChatRoutesDoNotConflict(t *testing.T) {
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	route := regexp.MustCompile(`mux\.Handle(?:Func)?\("([^"]+)"`)
	mux := http.NewServeMux()
	count := 0
	for _, file := range files {
		if strings.HasSuffix(file, "_test.go") {
			continue
		}
		source, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		for _, match := range route.FindAllSubmatch(source, -1) {
			pattern := string(match[1])
			count++
			func() {
				defer func() {
					if problem := recover(); problem != nil {
						t.Errorf("%s: %v", file, problem)
					}
				}()
				mux.HandleFunc(pattern, func(http.ResponseWriter, *http.Request) {})
			}()
		}
	}
	if count == 0 {
		t.Fatal("no routes found")
	}
}
