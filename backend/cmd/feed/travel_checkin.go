package main

import (
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// Match the existing composePostContent/formatMapCheckIn wire format, not an
// arbitrary mention of coordinates in a caption. A user-selected pin is
// self-declared evidence, not attested GPS.
var travelPinSuffix = regexp.MustCompile(` \[map:(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)\]$`)

func manualTravelPoint(firstLine string) (travelPoint, bool) {
	firstLine = strings.TrimSpace(firstLine)
	if !strings.HasPrefix(firstLine, "📍 ") {
		return travelPoint{}, false
	}
	match := travelPinSuffix.FindStringSubmatch(strings.TrimSpace(strings.TrimPrefix(firstLine, "📍 ")))
	if len(match) != 3 {
		return travelPoint{}, false
	}
	lat, latErr := strconv.ParseFloat(match[1], 64)
	lon, lonErr := strconv.ParseFloat(match[2], 64)
	if latErr != nil || lonErr != nil || math.Abs(lat) > 90 || math.Abs(lon) > 180 {
		return travelPoint{}, false
	}
	return travelPoint{lon, lat}, true
}

// Prefer the explicit check-in destination over the device location when
// posting about a previous trip. Never count both locations from one post.
func travelCheckinPoint(firstLine string, loc *postLocation, created time.Time) (travelPoint, time.Time, bool) {
	if point, ok := manualTravelPoint(firstLine); ok {
		return point, created, true
	}
	if validTravelCheckin(loc, created) {
		return travelPoint{*loc.Longitude, *loc.Latitude}, loc.CapturedAt, true
	}
	return travelPoint{}, time.Time{}, false
}
