package main

import "testing"

func BenchmarkTravelGeographyResolveSyntheticCheckins(b *testing.B) {
	geography, err := loadTravelGeography("")
	if err != nil {
		b.Fatal(err)
	}
	// Match the four city centers and offsets of TestTravelRealDataScaleIntegration.
	// The benchmark measures only the bundled in-memory resolver, not loading,
	// SQL, JSON decoding, authentication, or concurrent requests.
	centers := [...]travelPoint{
		{105.8542, 21.0285},
		{106.7009, 10.7769},
		{139.6503, 35.6762},
		{100.5018, 13.7563},
	}
	points := make([]travelPoint, travelMaxCheckins)
	for i := range points {
		row := i + 1
		base := centers[row%len(centers)]
		delta := float64(row) * 0.00000001
		points[i] = travelPoint{base[0] + delta, base[1] + delta}
	}

	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		point := points[i%len(points)]
		country, _ := geography.resolve(point[1], point[0])
		if country == "" {
			b.Fatal("synthetic check-in did not resolve to a country")
		}
	}
}
