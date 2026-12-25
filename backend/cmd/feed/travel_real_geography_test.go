package main

import (
	"math"
	"sync"
	"testing"
)

// The reviewed bundle is immutable after parsing. Every test can initialize
// this fixture independently, without repeatedly decoding the same data.
var bundledTravelGeographyFixture = sync.OnceValues(func() (*travelGeography, error) {
	return loadTravelGeography("")
})

func testBundledTravelGeography(t testing.TB) *travelGeography {
	t.Helper()
	g, err := bundledTravelGeographyFixture()
	if err != nil {
		t.Fatal(err)
	}
	return g
}

func TestTravelBundledGeography(t *testing.T) {
	g := testBundledTravelGeography(t)
	for _, tc := range []struct {
		name              string
		lat, lon          float64
		country, province string
	}{
		{"Hanoi", 21.0285, 105.8542, "VN", "01"},
		{"HCMC", 10.7769, 106.7009, "VN", "79"},
		{"Da Nang", 16.0544, 108.2022, "VN", "48"},
		{"Hue", 16.4637, 107.5909, "VN", "46"},
		{"Can Tho", 10.0452, 105.7469, "VN", "92"},
		{"Ha Long", 20.9500, 107.0800, "VN", "22"},
		{"Tokyo", 35.6762, 139.6503, "JP", ""},
		{"Bangkok", 13.7563, 100.5018, "TH", ""},
		{"Paris", 48.8566, 2.3522, "FR", ""},
		{"New York", 40.7128, -74.0060, "US", ""},
		{"Sydney", -33.8688, 151.2093, "AU", ""},
		{"Cao Bang", 22.6666, 106.25, "VN", "04"},
		{"Tuyen Quang", 21.82, 105.21, "VN", "08"},
		{"Dien Bien", 21.386, 103.02, "VN", "11"},
		{"Lai Chau", 22.386, 103.47, "VN", "12"},
		{"Son La", 21.325, 103.918, "VN", "14"},
		{"Lao Cai", 22.48, 103.97, "VN", "15"},
		{"Thai Nguyen", 21.594, 105.848, "VN", "19"},
		{"Lang Son", 21.853, 106.76, "VN", "20"},
		{"Bac Ninh", 21.18, 106.06, "VN", "24"},
		{"Viet Tri", 21.31, 105.40, "VN", "25"},
		{"Hai Phong", 20.8449, 106.6881, "VN", "31"},
		{"Hung Yen", 20.65, 106.05, "VN", "33"},
		{"Ninh Binh", 20.25, 105.97, "VN", "37"},
		{"Thanh Hoa", 19.806, 105.776, "VN", "38"},
		{"Vinh", 18.68, 105.681, "VN", "40"},
		{"Ha Tinh", 18.345, 105.902, "VN", "42"},
		{"Dong Ha", 16.816, 107.099, "VN", "44"},
		{"Quang Ngai", 15.12, 108.8, "VN", "51"},
		{"Pleiku", 13.98, 108, "VN", "52"},
		{"Nha Trang", 12.24, 109.19, "VN", "56"},
		{"Buon Ma Thuot", 12.667, 108.037, "VN", "66"},
		{"Da Lat", 11.94, 108.44, "VN", "68"},
		{"Bien Hoa", 10.95, 106.82, "VN", "75"},
		{"Tay Ninh", 11.3, 106.1, "VN", "80"},
		{"Cao Lanh", 10.46, 105.632, "VN", "82"},
		{"Vinh Long", 10.25, 105.97, "VN", "86"},
		{"Long Xuyen", 10.38, 105.44, "VN", "91"},
		{"Ca Mau", 9.18, 105.15, "VN", "96"},
		{"Ha Giang merged", 22.823, 104.983, "VN", "08"},
		{"Hoi An merged", 15.88, 108.33, "VN", "48"},
		{"Quy Nhon merged", 13.77, 109.22, "VN", "52"},
		{"Thu Dau Mot merged", 10.98, 106.65, "VN", "79"},
		{"Vung Tau merged", 10.35, 107.08, "VN", "79"},
		{"Phan Thiet merged", 10.93, 108.10, "VN", "68"},
		{"My Tho merged", 10.36, 106.35, "VN", "82"},
		{"Bac Lieu merged", 9.29, 105.72, "VN", "96"},
		{"Pacific Ocean", 0, -140, "", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c, p := g.resolve(tc.lat, tc.lon)
			if c != tc.country || p != tc.province {
				t.Fatalf("got %s/%s, want %s/%s", c, p, tc.country, tc.province)
			}
		})
	}
}

func TestTravelRingIndexMatchesLinear(t *testing.T) {
	r := make(travelRing, 2049)
	for i := 0; i < len(r)-1; i++ {
		angle := 2 * math.Pi * float64(i) / float64(len(r)-1)
		r[i] = travelPoint{math.Cos(angle) * 2, math.Sin(angle)}
	}
	r[len(r)-1] = r[0]
	index := indexTravelRing(r)
	for y := -1.2; y <= 1.2; y += 0.03125 {
		for x := -2.2; x <= 2.2; x += 0.125 {
			if a, b := travelRingContains(r, x, y), travelRingContainsIndexed(r, index, x, y); a != b {
				t.Fatalf("index differs at %f,%f", x, y)
			}
		}
	}
}

func TestTravelEdgeLatitudeRejectMatchesOriginal(t *testing.T) {
	points := []travelPoint{{0, 0}, {1, 0}, {0, 1}, {1, 1}, {-1, -1}, {1e-13, 1e-13}, {179, 89}, {-179, -89}}
	queries := []float64{-180, -90, -1, -1e-13, 0, 1e-13, 0.5, 1, 90, 180}
	for _, a := range points {
		for _, b := range points {
			for _, x := range queries {
				for _, y := range queries {
					cross := (x-a[0])*(b[1]-a[1]) - (y-a[1])*(b[0]-a[0])
					wantBoundary := math.Abs(cross) < 1e-12 && x >= math.Min(a[0], b[0]) && x <= math.Max(a[0], b[0]) && y >= math.Min(a[1], b[1]) && y <= math.Max(a[1], b[1])
					wantCrosses := !wantBoundary && (a[1] > y) != (b[1] > y) && x < (b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]
					boundary, crosses := travelEdge(a, b, x, y)
					if boundary != wantBoundary || crosses != wantCrosses {
						t.Fatalf("edge %v-%v at (%v,%v): got %t/%t want %t/%t", a, b, x, y, boundary, crosses, wantBoundary, wantCrosses)
					}
				}
			}
		}
	}
}

func FuzzTravelEdgeParity(f *testing.F) {
	for _, v := range [][6]float64{{0, 0, 1, 1, 0.5, 0.5}, {1, 0, 0, 0, 0, 0}, {179, 89, -179, -89, 0, 0}, {0, 0, 1e-13, 1e-13, 1e-13, 0}, {1, 1, 1, 1, 1, 1}, {0, 0, 1, 1, -1, -1}, {0, 0, 1, 1, 1, 2}} {
		f.Add(v[0], v[1], v[2], v[3], v[4], v[5])
	}
	f.Fuzz(func(t *testing.T, ax, ay, bx, by, x, y float64) {
		a, b := travelPoint{ax, ay}, travelPoint{bx, by}
		cross := (x-ax)*(by-ay) - (y-ay)*(bx-ax)
		wantBoundary := math.Abs(cross) < 1e-12 && x >= math.Min(ax, bx) && x <= math.Max(ax, bx) && y >= math.Min(ay, by) && y <= math.Max(ay, by)
		wantCrosses := !wantBoundary && (ay > y) != (by > y) && x < (bx-ax)*(y-ay)/(by-ay)+ax
		boundary, crosses := travelEdge(a, b, x, y)
		if boundary != wantBoundary || crosses != wantCrosses {
			t.Fatalf("edge %v-%v at (%v,%v): got %t/%t want %t/%t", a, b, x, y, boundary, crosses, wantBoundary, wantCrosses)
		}
	})
}

func BenchmarkTravelBundledGeography(b *testing.B) {
	g, err := loadTravelGeography("")
	if err != nil {
		b.Fatal(err)
	}
	points := []travelPoint{{105.8542, 21.0285}, {106.7009, 10.7769}, {108.2022, 16.0544}, {139.6503, 35.6762}, {-74.0060, 40.7128}, {2.3522, 48.8566}}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		p := points[i%len(points)]
		g.resolve(p[1], p[0])
	}
}
