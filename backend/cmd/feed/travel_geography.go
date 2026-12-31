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
const travelRingMaxBuckets = 256

type travelRingIndex struct {
	minX, minY, maxX, maxY float64
	bounded                bool
	offsets                []int
	edges                  []uint32
}

type travelArea struct {
	Country                string
	Province               string
	Polygon                travelPolygon
	Rings                  []travelRingIndex
	MinX, MinY, MaxX, MaxY float64
}
type travelGeography struct {
	Areas       []travelArea
	Version     string
	gridOffsets []int
	gridAreas   []uint32
	gridStep    int
}

func loadTravelGeography(path string) (*travelGeography, error) {
	if path == "" {
		return loadBundledTravelGeography(bundledTravelBoundaries)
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

func loadBundledTravelGeography(bundle []byte) (*travelGeography, error) {
	// The bundled collection has a canonical shape. The original parser
	// remains the fallback for any noncanonical future collection.
	g, err := readTravelGeographyWithParser(bytes.NewReader(bundle), true, parseBundledTravelGeography)
	if err == nil {
		return g, nil
	}
	return readTravelGeography(bytes.NewReader(bundle), true)
}

func readTravelGeography(reader io.Reader, compressed bool) (*travelGeography, error) {
	return readTravelGeographyWithParser(reader, compressed, parseTravelGeography)
}

func readTravelGeographyWithParser(reader io.Reader, compressed bool, parse func(*json.Decoder) (*travelGeography, error)) (*travelGeography, error) {
	if compressed {
		z, err := gzip.NewReader(reader)
		if err != nil {
			return nil, err
		}
		defer z.Close()
		reader = z
	}
	limited := &io.LimitedReader{R: reader, N: travelBoundaryMaxSize + 1}
	g, err := parse(json.NewDecoder(limited))
	if limited.N <= 0 {
		return nil, errors.New("boundary file exceeds size limit")
	}
	return g, err
}

type travelBoundaryFeature struct {
	Type       string
	Properties struct{ CountryCode, ProvinceCode string }
	Geometry   struct {
		Type        string
		Coordinates json.RawMessage
	}
}

func parseTravelGeography(dec *json.Decoder) (*travelGeography, error) {
	var doc struct {
		Type           string
		Version        string
		CatalogVersion string
		Features       []travelBoundaryFeature
	}
	if err := dec.Decode(&doc); err != nil {
		return nil, err
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return nil, errors.New("invalid trailing boundary data")
	}
	if !validTravelBoundaryVersion(doc.Type, doc.Version, doc.CatalogVersion) {
		return nil, errors.New("invalid boundary version")
	}
	g := &travelGeography{Version: doc.Version}
	provinces := map[string]bool{}
	countries := map[string]bool{}
	for _, f := range doc.Features {
		if err := appendTravelBoundaryFeature(g, provinces, countries, f); err != nil {
			return nil, err
		}
	}
	return finishTravelGeography(g, provinces, countries)
}

// Decode one feature at a time so neither the decoder's full-document buffer
// nor all raw coordinate arrays are retained alongside the geometry index.
func parseBundledTravelGeography(dec *json.Decoder) (*travelGeography, error) {
	var docType, version, catalogVersion string
	if err := expectTravelBoundaryTokens(dec, json.Delim('{'), "type"); err != nil {
		return nil, err
	}
	if err := dec.Decode(&docType); err != nil {
		return nil, err
	}
	if err := expectTravelBoundaryTokens(dec, "version"); err != nil {
		return nil, err
	}
	if err := dec.Decode(&version); err != nil {
		return nil, err
	}
	if err := expectTravelBoundaryTokens(dec, "catalogVersion"); err != nil {
		return nil, err
	}
	if err := dec.Decode(&catalogVersion); err != nil {
		return nil, err
	}
	if !validTravelBoundaryVersion(docType, version, catalogVersion) {
		return nil, errors.New("invalid boundary version")
	}
	g := &travelGeography{Version: version}
	provinces := map[string]bool{}
	countries := map[string]bool{}
	if err := expectTravelBoundaryTokens(dec, "features", json.Delim('[')); err != nil {
		return nil, err
	}
	for dec.More() {
		if err := decodeBundledTravelFeature(dec, g, provinces, countries); err != nil {
			return nil, err
		}
	}
	if err := expectTravelBoundaryTokens(dec, json.Delim(']'), json.Delim('}')); err != nil {
		return nil, err
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return nil, errors.New("invalid trailing boundary data")
	}
	return finishTravelGeography(g, provinces, countries)
}

func validTravelBoundaryVersion(docType, version, catalogVersion string) bool {
	return docType == "FeatureCollection" && strings.TrimSpace(version) != "" && catalogVersion == travelCatalogVersion
}

func expectTravelBoundaryTokens(dec *json.Decoder, tokens ...json.Token) error {
	for _, want := range tokens {
		got, err := dec.Token()
		if err != nil {
			return err
		}
		if got != want {
			return errors.New("noncanonical bundled boundary data")
		}
	}
	return nil
}

// Canonical features have type and properties before geometry, and geometry
// type before coordinates. Decode typed coordinates directly, without copying
// a RawMessage and parsing the same coordinate array again.
func decodeBundledTravelFeature(dec *json.Decoder, g *travelGeography, provinces, countries map[string]bool) error {
	var f travelBoundaryFeature
	if err := expectTravelBoundaryTokens(dec, json.Delim('{'), "type"); err != nil {
		return err
	}
	if err := dec.Decode(&f.Type); err != nil {
		return err
	}
	if err := expectTravelBoundaryTokens(dec, "properties"); err != nil {
		return err
	}
	if err := dec.Decode(&f.Properties); err != nil {
		return err
	}
	if !validTravelBoundaryFeature(f) {
		return errors.New("invalid boundary feature code")
	}
	if err := expectTravelBoundaryTokens(dec, "geometry", json.Delim('{'), "type"); err != nil {
		return err
	}
	if err := dec.Decode(&f.Geometry.Type); err != nil {
		return err
	}
	if err := expectTravelBoundaryTokens(dec, "coordinates"); err != nil {
		return err
	}
	var polygons []travelPolygon
	switch f.Geometry.Type {
	case "Polygon":
		var polygon travelPolygon
		if err := dec.Decode(&polygon); err != nil {
			return err
		}
		polygons = []travelPolygon{polygon}
	case "MultiPolygon":
		if err := dec.Decode(&polygons); err != nil {
			return err
		}
	default:
		return errors.New("unsupported boundary geometry")
	}
	if err := expectTravelBoundaryTokens(dec, json.Delim('}'), json.Delim('}')); err != nil {
		return err
	}
	return appendTravelBoundaryPolygons(g, provinces, countries, f.Properties.CountryCode, f.Properties.ProvinceCode, polygons)
}

func validTravelBoundaryFeature(f travelBoundaryFeature) bool {
	c, p := f.Properties.CountryCode, f.Properties.ProvinceCode
	region, err := language.ParseRegion(c)
	return f.Type == "Feature" && err == nil && len(c) == 2 && region.String() == c && region.IsCountry() && (p == "" || c == "VN" && knownTravelProvince(p))
}

func appendTravelBoundaryFeature(g *travelGeography, provinces, countries map[string]bool, f travelBoundaryFeature) error {
	if !validTravelBoundaryFeature(f) {
		return errors.New("invalid boundary feature code")
	}
	var polygons []travelPolygon
	switch f.Geometry.Type {
	case "Polygon":
		var polygon travelPolygon
		if err := json.Unmarshal(f.Geometry.Coordinates, &polygon); err != nil {
			return err
		}
		polygons = []travelPolygon{polygon}
	case "MultiPolygon":
		if err := json.Unmarshal(f.Geometry.Coordinates, &polygons); err != nil {
			return err
		}
	default:
		return errors.New("unsupported boundary geometry")
	}
	return appendTravelBoundaryPolygons(g, provinces, countries, f.Properties.CountryCode, f.Properties.ProvinceCode, polygons)
}

func appendTravelBoundaryPolygons(g *travelGeography, provinces, countries map[string]bool, c, p string, polygons []travelPolygon) error {
	if len(polygons) == 0 {
		return errors.New("empty boundary")
	}
	for _, poly := range polygons {
		area, err := newTravelArea(c, p, poly)
		if err != nil {
			return err
		}
		g.Areas = append(g.Areas, area)
	}
	if p != "" {
		provinces[p] = true
	} else {
		countries[c] = true
	}
	return nil
}

func finishTravelGeography(g *travelGeography, provinces, countries map[string]bool) (*travelGeography, error) {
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
		}
		index := indexTravelRing(ring)
		a.MinX = math.Min(a.MinX, index.minX)
		a.MaxX = math.Max(a.MaxX, index.maxX)
		a.MinY = math.Min(a.MinY, index.minY)
		a.MaxY = math.Max(a.MaxY, index.maxY)
		a.Rings = append(a.Rings, index)
	}
	return a, nil
}

// Index large rings by latitude so ray casting visits only edges that can cross the query latitude.
func indexTravelRing(r travelRing) travelRingIndex {
	if len(r) == 0 {
		return travelRingIndex{}
	}
	index := travelRingIndex{minX: 180, maxX: -180, minY: 90, maxY: -90, bounded: true}
	for _, p := range r {
		if p[0] < index.minX {
			index.minX = p[0]
		}
		if p[0] > index.maxX {
			index.maxX = p[0]
		}
		if p[1] < index.minY {
			index.minY = p[1]
		}
		if p[1] > index.maxY {
			index.maxY = p[1]
		}
	}
	if len(r) < 128 || index.minY == index.maxY {
		return index
	}
	// Compact contiguous edge ranges preserve exact original edge order.
	buckets := min(travelRingMaxBuckets, max(4, (len(r)-1)/16))
	index.offsets = make([]int, buckets+1)
	for i := 1; i < len(r); i++ {
		lo := index.bucket(math.Min(r[i-1][1], r[i][1]))
		hi := index.bucket(math.Max(r[i-1][1], r[i][1]))
		for b := lo; b <= hi; b++ {
			index.offsets[b+1]++
		}
	}
	for i := 1; i < len(index.offsets); i++ {
		index.offsets[i] += index.offsets[i-1]
	}
	index.edges = make([]uint32, index.offsets[buckets])
	next := append([]int(nil), index.offsets[:buckets]...)
	for i := 1; i < len(r); i++ {
		lo := index.bucket(math.Min(r[i-1][1], r[i][1]))
		hi := index.bucket(math.Max(r[i-1][1], r[i][1]))
		for b := lo; b <= hi; b++ {
			index.edges[next[b]] = uint32(i)
			next[b]++
		}
	}
	return index
}

func (r *travelRingIndex) bucket(y float64) int {
	buckets := len(r.offsets) - 1
	return max(0, min(buckets-1, int((y-r.minY)/(r.maxY-r.minY)*float64(buckets))))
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
	if index.bounded && (x < index.minX || x > index.maxX || y < index.minY || y > index.maxY) {
		return false
	}
	if len(index.offsets) > 0 {
		bucket := index.bucket(y)
		for _, i := range index.edges[index.offsets[bucket]:index.offsets[bucket+1]] {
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

func (a *travelArea) contains(x, y float64) bool {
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

// A finer grid reduces candidate polygons without rounding check-in coordinates.
// Bound amplification for operator-supplied polygons with very broad extents.
const travelFineGridMaxEntries = 4_000_000

func (g *travelGeography) gridX(x float64) int {
	return max(0, min(360/g.gridStep-1, int((x+180)/float64(g.gridStep))))
}
func (g *travelGeography) gridY(y float64) int {
	return max(0, min(180/g.gridStep-1, int((y+90)/float64(g.gridStep))))
}
func (g *travelGeography) buildIndex() {
	g.gridStep = 1
	entries := 0
	for i := range g.Areas {
		a := &g.Areas[i]
		entries += (g.gridX(a.MaxX) - g.gridX(a.MinX) + 1) * (g.gridY(a.MaxY) - g.gridY(a.MinY) + 1)
		if entries > travelFineGridMaxEntries {
			g.gridStep = 5
			break
		}
	}
	width := 360 / g.gridStep
	g.gridOffsets = make([]int, width*(180/g.gridStep)+1)
	for i := range g.Areas {
		a := &g.Areas[i]
		for y := g.gridY(a.MinY); y <= g.gridY(a.MaxY); y++ {
			for x := g.gridX(a.MinX); x <= g.gridX(a.MaxX); x++ {
				g.gridOffsets[y*width+x+1]++
			}
		}
	}
	for i := 1; i < len(g.gridOffsets); i++ {
		g.gridOffsets[i] += g.gridOffsets[i-1]
	}
	g.gridAreas = make([]uint32, g.gridOffsets[len(g.gridOffsets)-1])
	next := append([]int(nil), g.gridOffsets[:len(g.gridOffsets)-1]...)
	for i := range g.Areas {
		a := &g.Areas[i]
		for y := g.gridY(a.MinY); y <= g.gridY(a.MaxY); y++ {
			for x := g.gridX(a.MinX); x <= g.gridX(a.MaxX); x++ {
				key := y*width + x
				g.gridAreas[next[key]] = uint32(i)
				next[key]++
			}
		}
	}
}

func (g *travelGeography) resolve(lat, lon float64) (country, province string) {
	if g == nil || math.IsNaN(lat) || math.IsNaN(lon) || math.Abs(lat) > 90 || math.Abs(lon) > 180 {
		return "", ""
	}
	provinceAmbiguous := false
	count := len(g.Areas)
	var candidates []uint32
	indexed := g.gridOffsets != nil
	if indexed {
		key := g.gridY(lat)*(360/g.gridStep) + g.gridX(lon)
		candidates = g.gridAreas[g.gridOffsets[key]:g.gridOffsets[key+1]]
		count = len(candidates)
	}
	for i := 0; i < count; i++ {
		area := i
		if indexed {
			area = int(candidates[i])
		}
		a := &g.Areas[area]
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
