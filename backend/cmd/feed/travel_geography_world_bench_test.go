package main

import (
	"crypto/sha256"
	"encoding/hex"
	"math"
	"math/rand"
	"testing"
)

func geographyWorldPoints() []travelPoint {
	rng := rand.New(rand.NewSource(42))
	points := make([]travelPoint, 0, 12000)
	for range 6000 {
		points = append(points, travelPoint{rng.Float64()*360 - 180, rng.Float64()*180 - 90})
	}
	for range 6000 {
		points = append(points, travelPoint{102 + rng.Float64()*8, 8 + rng.Float64()*16})
	}
	return points
}

func TestGeographyWorldFingerprint(t *testing.T) {
	g, err := loadTravelGeography("")
	if err != nil {
		t.Fatal(err)
	}
	h := sha256.New()
	for _, p := range geographyWorldPoints() {
		country, province := g.resolve(p[1], p[0])
		_, _ = h.Write([]byte(country + "/" + province + "\n"))
	}
	// Fingerprint captured before changing the index, for this reviewed bundle.
	const version = "hdx-vnm-2026-12-08_ne-datahub-2026-12-10"
	const want = "ff4dcb292d5153557c9a1329e83e4392f70a5ea5d10d9c54cc9a5a83de1c4fd6"
	if g.Version == version {
		if got := hex.EncodeToString(h.Sum(nil)); got != want {
			t.Fatalf("bundled geography fingerprint %s, want %s", got, want)
		}
	}
	// The independent no-grid resolution remains applicable to future bundles.
	linear := &travelGeography{Areas: g.Areas}
	for _, p := range geographyWorldPoints() {
		country, province := g.resolve(p[1], p[0])
		wantCountry, wantProvince := linear.resolve(p[1], p[0])
		if country != wantCountry || province != wantProvince {
			t.Fatalf("coordinate %v: got %s/%s want %s/%s", p, country, province, wantCountry, wantProvince)
		}
	}
}

func BenchmarkTravelGeographyResolveWorld(b *testing.B) {
	g, err := loadTravelGeography("")
	if err != nil {
		b.Fatal(err)
	}
	points := geographyWorldPoints()
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		p := points[i%len(points)]
		_, _ = g.resolve(p[1], p[0])
	}
}
func BenchmarkTravelGeographyLoadBundled(b *testing.B) {
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		g, err := loadTravelGeography("")
		if err != nil || g == nil {
			b.Fatal(err)
		}
	}
}

func TestTravelGridBoundaryParity(t *testing.T) {
	rectangle := func(x, y, w, h float64) travelPolygon {
		return travelPolygon{travelRing{{x, y}, {x + w, y}, {x + w, y + h}, {x, y + h}, {x, y}}}
	}
	g := &travelGeography{}
	for _, fixture := range []struct {
		country, province string
		polygon           travelPolygon
	}{
		{"VN", "", rectangle(100, 10, 4, 4)},
		{"VN", "01", rectangle(101, 11, 2, 2)},
		{"VN", "02", rectangle(102, 12, 2, 2)},
		{"TH", "", rectangle(104, 10, 2, 4)},
		{"FJ", "", rectangle(179, -20, 1, 1)},
		{"FJ", "", rectangle(-180, -20, 1, 1)},
	} {
		area, err := newTravelArea(fixture.country, fixture.province, fixture.polygon)
		if err != nil {
			t.Fatal(err)
		}
		g.Areas = append(g.Areas, area)
	}
	linear := &travelGeography{Areas: g.Areas}
	g.buildIndex()
	points := []travelPoint{{0, 0}, {180, -20}, {-180, -20}, {180, -19}, {-180, -19}, {179, -19.5}, {-179, -19.5}}
	for y := 9.; y <= 15; y += 0.5 {
		for x := 99.; x <= 107; x += 0.5 {
			points = append(points, travelPoint{x, y}, travelPoint{math.Nextafter(x, math.Inf(-1)), y}, travelPoint{math.Nextafter(x, math.Inf(1)), y})
		}
	}
	for _, p := range points {
		c, province := g.resolve(p[1], p[0])
		wc, wp := linear.resolve(p[1], p[0])
		if c != wc || province != wp {
			t.Fatalf("%v: indexed %s/%s, linear %s/%s", p, c, province, wc, wp)
		}
	}
}

func TestTravelGridBroadExtentsFallback(t *testing.T) {
	polygon := travelPolygon{travelRing{{-179, -90}, {0, -90}, {179, -90}, {179, 90}, {0, 90}, {-179, 90}, {-179, -90}}}
	g := &travelGeography{}
	for range 65 {
		area, err := newTravelArea("FJ", "", polygon)
		if err != nil {
			t.Fatal(err)
		}
		g.Areas = append(g.Areas, area)
	}
	g.buildIndex()
	if g.gridStep != 5 {
		t.Fatalf("broad extents must use coarse grid, got %d", g.gridStep)
	}
	linear := &travelGeography{Areas: g.Areas}
	for _, p := range []travelPoint{{-180, 0}, {-179, 0}, {0, 0}, {179, 90}, {180, 0}} {
		c, province := g.resolve(p[1], p[0])
		wc, wp := linear.resolve(p[1], p[0])
		if c != wc || province != wp {
			t.Fatalf("%v: indexed %s/%s, linear %s/%s", p, c, province, wc, wp)
		}
	}
}

func FuzzTravelIndexedRingParity(f *testing.F) {
	for _, n := range []uint16{3, 4, 126, 127, 128, 511, 512, 2048} {
		f.Add(n, uint64(42), 0.0, 0.0)
		f.Add(n, uint64(0), 1.0, -1.0)
	}
	f.Fuzz(func(t *testing.T, n uint16, seed uint64, x, y float64) {
		if math.IsNaN(x) || math.IsNaN(y) || math.Abs(x) > 180 || math.Abs(y) > 90 {
			return
		}
		count := 3 + int(n)%2046
		ring := make(travelRing, count+1)
		rng := rand.New(rand.NewSource(int64(seed)))
		for i := 0; i < count; i++ {
			a := 2 * math.Pi * float64(i) / float64(count)
			radius := 0.5 + rng.Float64()
			ring[i] = travelPoint{radius * math.Cos(a), radius * math.Sin(a)}
		}
		ring[count] = ring[0]
		index := indexTravelRing(ring)
		for _, p := range []travelPoint{{x, y}, ring[int(seed%uint64(count))], {0, 0}} {
			if want, got := travelRingContains(ring, p[0], p[1]), travelRingContainsIndexed(ring, index, p[0], p[1]); got != want {
				t.Fatalf("%d edges, %v: indexed %t, linear %t", count, p, got, want)
			}
		}
	})
}
