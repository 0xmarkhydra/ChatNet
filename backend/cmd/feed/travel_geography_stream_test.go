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

func TestBundledGeographyFeatureBoundaries(t *testing.T) {
	// Small geometry fixtures isolate the streamed feature parser from the
	// much larger country catalog and avoid a second full-bundle decode.
	feature := func(country, province, geometry, coords string) string {
		return `{"type":"Feature","properties":{"countryCode":"` + country + `","provinceCode":"` + province + `"},"geometry":{"type":"` + geometry + `","coordinates":` + coords + `}}`
	}
	const square = `[[[0,0],[4,0],[4,4],[0,4],[0,0]]]`
	const hole = `[[[0,0],[4,0],[4,4],[0,4],[0,0]],[[1,1],[1,2],[2,2],[2,1],[1,1]]]`
	const multi = `[[[[0,0],[1,0],[1,1],[0,0]]],[[[5,5],[6,5],[6,6],[5,5]]]]`
	for _, tc := range []struct {
		name, raw string
		areas     int
	}{
		{"polygon", feature("VN", "", "Polygon", square), 1},
		{"province_with_hole", feature("VN", travelProvinces[0].Code, "Polygon", hole), 1},
		{"multi_polygon", feature("JP", "", "MultiPolygon", multi), 2},
		{"lowercase_country", feature("vn", "", "Polygon", square), 0},
		{"foreign_province", feature("JP", travelProvinces[0].Code, "Polygon", square), 0},
		{"unsupported_geometry", feature("VN", "", "Point", `[0,0]`), 0},
		{"empty_multi", feature("VN", "", "MultiPolygon", `[]`), 0},
		{"coordinates_wrong_shape", feature("VN", "", "Polygon", `"not coordinates"`), 0},
		{"multi_wrong_shape", feature("VN", "", "MultiPolygon", `"not polygons"`), 0},
		{"feature_truncated", strings.TrimSuffix(feature("VN", "", "Polygon", square), "}"), 0},
		{"missing_geometry", `{"type":"Feature","properties":{"countryCode":"VN","provinceCode":""}}`, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := &travelGeography{}
			provinces, countries := map[string]bool{}, map[string]bool{}
			err := decodeBundledTravelFeature(json.NewDecoder(strings.NewReader(tc.raw)), got, provinces, countries)
			if tc.areas == 0 {
				if err == nil || len(got.Areas) != 0 || len(provinces) != 0 || len(countries) != 0 {
					t.Fatal("invalid single-feature fixture accepted or indexed")
				}
				return
			}
			if err != nil || len(got.Areas) != tc.areas {
				t.Fatalf("decode areas=%d want=%d: %v", len(got.Areas), tc.areas, err)
			}
			var f travelBoundaryFeature
			if e := json.Unmarshal([]byte(tc.raw), &f); e != nil {
				t.Fatal(e)
			}
			want := &travelGeography{}
			p, c := map[string]bool{}, map[string]bool{}
			if e := appendTravelBoundaryFeature(want, p, c, f); e != nil || !reflect.DeepEqual(got, want) || !reflect.DeepEqual(p, provinces) || !reflect.DeepEqual(c, countries) {
				t.Fatal("small streamed feature differs from reference decoder", e)
			}
		})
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
