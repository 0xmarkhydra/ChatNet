// Command routelist prints the routes registered by each service directory
// given on the command line as JSON: {"cmd/chat": ["GET /api/...", ...]}.
// Used by scripts/api-contract-check.mjs.
package main

import (
	"encoding/json"
	"fmt"
	"os"

	"chatnet/internal/routecontract"
)

func main() {
	out := map[string][]string{}
	for _, dir := range os.Args[1:] {
		routes, err := routecontract.Parse(dir)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(2)
		}
		list := make([]string, 0, len(routes))
		for _, r := range routes {
			list = append(list, r.String())
		}
		out[dir] = list
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	_ = enc.Encode(out)
}
