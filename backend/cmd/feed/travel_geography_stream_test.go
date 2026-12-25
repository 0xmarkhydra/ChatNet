package main

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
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
}
