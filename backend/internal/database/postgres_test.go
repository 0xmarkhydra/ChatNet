package database

import "testing"

func TestPoolConfigTurnsOffJITUnlessTheURLSetsIt(t *testing.T) {
	for url, want := range map[string]string{
		"postgres://u@localhost/db":        "off",
		"postgres://u@localhost/db?jit=on": "on",
	} {
		cfg, err := poolConfig(url)
		if err != nil {
			t.Fatal(err)
		}
		if got := cfg.ConnConfig.RuntimeParams["jit"]; got != want {
			t.Fatalf("%s: jit=%q want %q", url, got, want)
		}
	}
}
