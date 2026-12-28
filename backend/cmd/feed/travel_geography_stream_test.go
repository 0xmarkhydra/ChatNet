package main

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestBundledGeographyStreamParity(t *testing.T) {
	old, err := readTravelGeography(bytes.NewReader(bundledTravelBoundaries), true)
	if err != nil {
		t.Fatal(err)
	}
	streamed, err := readTravelGeographyWithParser(bytes.NewReader(bundledTravelBoundaries), true, parseBundledTravelGeography)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(old, streamed) {
		t.Fatal("streamed bundle differs from original geometry or index")
	}
	t.Logf("Exact parity across %d indexed polygon areas", len(streamed.Areas))
}

func TestBundledGeographyStreamRejectsNoncanonical(t *testing.T) {
	for _, raw := range []string{
		"null", "[]", "{}", `{"type":"FeatureCollection","type":"FeatureCollection"}`,
		`{"unknown":0}`, `{"features":null}`, `{"features":[null]}`,
		`{"features":[}`, `{"features":[]}` + " {}",
	} {
		if g, err := parseBundledTravelGeography(json.NewDecoder(strings.NewReader(raw))); err == nil || g != nil {
			t.Fatalf("accepted invalid/noncanonical input %q", raw)
		}
	}
}

func TestBundledGeographyFallback(t *testing.T) {
	// A complete but deliberately noncanonical synthetic collection checks
	// the compatibility fallback without recompressing the large real bundle.
	features := []map[string]any{}
	polygon := travelPolygon{travelRing{{0, 0}, {1, 0}, {1, 1}, {0, 0}}}
	add := func(country, province string) {
		features = append(features, map[string]any{
			"type":       "Feature",
			"properties": map[string]string{"countryCode": country, "provinceCode": province},
			"geometry":   map[string]any{"type": "Polygon", "coordinates": polygon},
		})
	}
	for a := 'A'; a <= 'Z'; a++ {
		for b := 'A'; b <= 'Z'; b++ {
			code := string([]rune{a, b})
			if validTravelWish(code) {
				add(code, "")
			}
		}
	}
	for _, province := range travelProvinces {
		add("VN", province.Code)
	}
	raw, err := json.Marshal(map[string]any{
		"fixture_unknown": true, "type": "FeatureCollection",
		"version": "synthetic-fallback", "catalogVersion": travelCatalogVersion, "features": features,
	})
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	w := gzip.NewWriter(&out)
	if _, err = w.Write(raw); err != nil {
		t.Fatal(err)
	}
	if err = w.Close(); err != nil {
		t.Fatal(err)
	}
	if g, err := readTravelGeographyWithParser(bytes.NewReader(out.Bytes()), true, parseBundledTravelGeography); err == nil || g != nil {
		t.Fatal("stream unexpectedly accepted noncanonical fixture")
	}
	want, err := readTravelGeography(bytes.NewReader(out.Bytes()), true)
	if err != nil {
		t.Fatal(err)
	}
	got, err := loadBundledTravelGeography(out.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatal("fallback geometry differs")
	}

	// Operator-supplied file overrides must preserve the exact validated
	// index and fail closed for incomplete or corrupted input.
	dir := t.TempDir()
	write := func(name string, data []byte) string {
		t.Helper()
		path := filepath.Join(dir, name)
		if e := os.WriteFile(path, data, 0600); e != nil {
			t.Fatal(e)
		}
		return path
	}
	for _, path := range []string{write("valid.geojson", raw), write("valid.GZ", out.Bytes())} {
		g, e := loadTravelGeography(path)
		if e != nil || !reflect.DeepEqual(g, want) {
			t.Fatal("file override differs from validated geometry", e)
		}
	}
	corrupt := bytes.Clone(out.Bytes())
	corrupt[len(corrupt)-8] ^= 1 // Corrupt the gzip checksum, not the JSON.
	wrongCatalog := bytes.Replace(raw, []byte(`"catalogVersion":"`+travelCatalogVersion+`"`), []byte(`"catalogVersion":"wrong-fixture-version"`), 1)
	if bytes.Equal(wrongCatalog, raw) {
		t.Fatal("fixture catalog replacement failed")
	}
	for _, path := range []string{
		filepath.Join(dir, "missing.geojson"),
		write("empty.geojson", nil),
		write("wrong-suffix.gz", raw),
		write("truncated.gz", out.Bytes()[:len(out.Bytes())-4]),
		write("checksum.gz", corrupt),
		write("wrong-catalog.geojson", wrongCatalog),
		write("trailing.geojson", append(bytes.Clone(raw), []byte(" {}")...)),
	} {
		if g, e := loadTravelGeography(path); e == nil || g != nil {
			t.Fatal("accepted invalid boundary override", filepath.Base(path))
		}
	}
	// A sparse file exercises the metadata size guard without allocating
	// the full payload or increasing normal test memory use.
	oversized := write("oversized.geojson", nil)
	if e := os.Truncate(oversized, travelBoundaryMaxSize+1); e != nil {
		t.Fatal(e)
	}
	if g, e := loadTravelGeography(oversized); e == nil || g != nil || e.Error() != "invalid boundary file size" {
		t.Fatal("oversized override did not fail size guard", e)
	}
}
