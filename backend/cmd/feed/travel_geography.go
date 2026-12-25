package main

import (
	"bytes"
	"compress/gzip"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"os"
	"strings"

	"golang.org/x/text/language"
)

// The operator supplies reviewed WGS84 polygons, not client-supplied country
// codes or reverse-geocoded display strings. No coordinates leave the service.
type travelPoint [2]float64
type travelRing []travelPoint
type travelPolygon []travelRing

//go:embed traveldata/boundaries.geojson.gz
var bundledTravelBoundaries []byte

const travelBoundaryMaxSize = 128 << 20
const travelRingBuckets = 128

type travelRingIndex struct {
	minY, maxY float64
	buckets    [][]int
}

type travelArea struct {
	Country                string
	Province               string
	Polygon                travelPolygon
	Rings                  []travelRingIndex
	MinX, MinY, MaxX, MaxY float64
}
type travelGeography struct {
	Areas   []travelArea
	Version string
	grid    map[int][]int
}

func loadTravelGeography(path string) (*travelGeography, error) {
	if path == "" {
		return readTravelGeography(bytes.NewReader(bundledTravelBoundaries), true)
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil || info.Size() > travelBoundaryMaxSize {
		return nil, errors.New("invalid boundary file size")
	}
	return readTravelGeography(file, strings.HasSuffix(strings.ToLower(path), ".gz"))
}

func readTravelGeography(reader io.Reader, compressed bool) (*travelGeography, error) {
	if compressed {
		z, err := gzip.NewReader(reader)
		if err != nil {
			return nil, err
		}
		defer z.Close()
		reader = z
	}
	limited := &io.LimitedReader{R: reader, N: travelBoundaryMaxSize + 1}
	g, err := parseTravelGeography(json.NewDecoder(limited))
	if limited.N <= 0 {
		return nil, errors.New("boundary file exceeds size limit")
	}
	return g, err
}

func parseTravelGeography(dec *json.Decoder) (*travelGeography, error) {
	var doc struct {
		Type           string
		Version        string
		CatalogVersion string
		Features       []struct {
			Type       string
			Properties struct{ CountryCode, ProvinceCode string }
			Geometry   struct {
				Type        string
				Coordinates json.RawMessage
			}
		}
	}
	if err := dec.Decode(&doc); err != nil {
		return nil, err
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return nil, errors.New("invalid trailing boundary data")
	}
	if doc.Type != "FeatureCollection" || strings.TrimSpace(doc.Version) == "" || doc.CatalogVersion != travelCatalogVersion {
		return nil, errors.New("invalid boundary version")
	}
	g := &travelGeography{Version: doc.Version}
	provinces := map[string]bool{}
	countries := map[string]bool{}
	for _, f := range doc.Features {
		c, p := f.Properties.CountryCode, f.Properties.ProvinceCode
		region, err := language.ParseRegion(c)
		if f.Type != "Feature" || err != nil || len(c) != 2 || region.String() != c || !region.IsCountry() || (p != "" && (c != "VN" || !knownTravelProvince(p))) {
			return nil, errors.New("invalid boundary feature code")
		}
		var polygons []travelPolygon
		switch f.Geometry.Type {
		case "Polygon":
			var polygon travelPolygon
			if err := json.Unmarshal(f.Geometry.Coordinates, &polygon); err != nil {
				return nil, err
			}
			polygons = []travelPolygon{polygon}
		case "MultiPolygon":
			if err := json.Unmarshal(f.Geometry.Coordinates, &polygons); err != nil {
				return nil, err
			}
		default:
			return nil, errors.New("unsupported boundary geometry")
		}
		if len(polygons) == 0 {
			return nil, errors.New("empty boundary")
		}
		for _, poly := range polygons {
			area, err := newTravelArea(c, p, poly)
			if err != nil {
				return nil, err
			}
			g.Areas = append(g.Areas, area)
		}
		if p != "" {
			provinces[p] = true
		} else {
			countries[c] = true
		}
	}
	if len(provinces) != len(travelProvinces) || len(countries) < 190 || !countries["VN"] {
		return nil, fmt.Errorf("incomplete boundary coverage: %d provinces, %d countries", len(provinces), len(countries))
	}
	g.buildIndex()
	return g, nil
}

func newTravelArea(country, province string, poly travelPolygon) (travelArea, error) {
	a := travelArea{Country: country, Province: province, Polygon: poly, MinX: 180, MinY: 90, MaxX: -180, MaxY: -90}
	if len(poly) == 0 {
		return a, errors.New("empty polygon")
	}
	a.Rings = make([]travelRingIndex, 0, len(poly))
	for _, ring := range poly {
		if len(ring) < 4 || ring[0] != ring[len(ring)-1] {
			return a, errors.New("invalid polygon ring")
		}
		for i, v := range ring {
			if math.IsNaN(v[0]) || math.IsNaN(v[1]) || math.Abs(v[0]) > 180 || math.Abs(v[1]) > 90 {
				return a, errors.New("invalid boundary point")
			}
			// Require antimeridian-cut RFC 7946 polygons.
			if i > 0 && math.Abs(v[0]-ring[i-1][0]) > 180 {
				return a, errors.New("uncut antimeridian polygon")
			}
			a.MinX = math.Min(a.MinX, v[0])
			a.MaxX = math.Max(a.MaxX, v[0])
			a.MinY = math.Min(a.MinY, v[1])
			a.MaxY = math.Max(a.MaxY, v[1])
		}
		a.Rings = append(a.Rings, indexTravelRing(ring))
	}
	return a, nil
}

// Index large rings by latitude so ray casting visits only edges that can cross the query latitude.
func indexTravelRing(r travelRing) travelRingIndex {
	var index travelRingIndex
	if len(r) < 512 {
		return index
	}
	index.minY, index.maxY = 90, -90
	for _, p := range r {
		index.minY = math.Min(index.minY, p[1])
		index.maxY = math.Max(index.maxY, p[1])
	}
	if index.minY == index.maxY {
		return travelRingIndex{}
	}
	index.buckets = make([][]int, travelRingBuckets)
	for i := 1; i < len(r); i++ {
		lo := index.bucket(math.Min(r[i-1][1], r[i][1]))
		hi := index.bucket(math.Max(r[i-1][1], r[i][1]))
		for b := lo; b <= hi; b++ {
			index.buckets[b] = append(index.buckets[b], i)
		}
	}
	return index
}

func (r travelRingIndex) bucket(y float64) int {
	return max(0, min(travelRingBuckets-1, int((y-r.minY)/(r.maxY-r.minY)*travelRingBuckets)))
}

func travelEdge(a, b travelPoint, x, y float64) (boundary, crosses bool) {
	if (y < a[1] && y < b[1]) || (y > a[1] && y > b[1]) {
		return false, false
	}
	cross := (x-a[0])*(b[1]-a[1]) - (y-a[1])*(b[0]-a[0])
	if math.Abs(cross) < 1e-12 && x >= math.Min(a[0], b[0]) && x <= math.Max(a[0], b[0]) && y >= math.Min(a[1], b[1]) && y <= math.Max(a[1], b[1]) {
		return true, false
	}
	return false, (a[1] > y) != (b[1] > y) && x < (b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]
}

func travelRingContains(r travelRing, x, y float64) bool {
	return travelRingContainsIndexed(r, travelRingIndex{}, x, y)
}

func travelRingContainsIndexed(r travelRing, index travelRingIndex, x, y float64) bool {
	inside := false
	if len(index.buckets) > 0 {
		if y < index.minY || y > index.maxY {
			return false
		}
		for _, i := range index.buckets[index.bucket(y)] {
			boundary, crosses := travelEdge(r[i-1], r[i], x, y)
			if boundary {
				return true
			}
			if crosses {
				inside = !inside
			}
		}
		return inside
	}
	for i := 1; i < len(r); i++ {
		boundary, crosses := travelEdge(r[i-1], r[i], x, y)
		if boundary {
			return true
		}
		if crosses {
			inside = !inside
		}
	}
	return inside
}

func (a travelArea) contains(x, y float64) bool {
	if x < a.MinX || x > a.MaxX || y < a.MinY || y > a.MaxY || !travelRingContainsIndexed(a.Polygon[0], a.Rings[0], x, y) {
		return false
	}
	for i, hole := range a.Polygon[1:] {
		if travelRingContainsIndexed(hole, a.Rings[i+1], x, y) {
			return false
		}
	}
	return true
}

// Five-degree grid limits candidate polygons without rounding check-in coordinates.
func travelGridX(x float64) int { return max(0, min(71, int((x+180)/5))) }
func travelGridY(y float64) int { return max(0, min(35, int((y+90)/5))) }
func (g *travelGeography) buildIndex() {
	g.grid = make(map[int][]int)
	for i, a := range g.Areas {
		for y := travelGridY(a.MinY); y <= travelGridY(a.MaxY); y++ {
			for x := travelGridX(a.MinX); x <= travelGridX(a.MaxX); x++ {
				key := y*72 + x
				g.grid[key] = append(g.grid[key], i)
			}
		}
	}
}

func (g *travelGeography) resolve(lat, lon float64) (country, province string) {
	if g == nil || math.IsNaN(lat) || math.IsNaN(lon) || math.Abs(lat) > 90 || math.Abs(lon) > 180 {
		return "", ""
	}
	provinceAmbiguous := false
	candidates := g.grid[travelGridY(lat)*72+travelGridX(lon)]
	if g.grid == nil {
		candidates = make([]int, len(g.Areas))
		for i := range candidates {
			candidates[i] = i
		}
	}
	for _, i := range candidates {
		a := g.Areas[i]
		if !a.contains(lon, lat) {
			continue
		}
		if country != "" && country != a.Country {
			return "", ""
		}
		country = a.Country
		if a.Province != "" {
			if province != "" && province != a.Province {
				provinceAmbiguous = true
			}
			province = a.Province
		}
	}
	if provinceAmbiguous {
		province = ""
	}
	return country, province
}
