package main

import (
	"testing"

	"chatnet/internal/routecontract"
)

// SOCCO-230: every route found in this service's source must reject a
// missing, malformed, forged, expired or revoked session unless it is listed
// below with the credential it checks instead.
var routeExceptions = map[string]routecontract.Exception{
	"GET /health":                      {Access: routecontract.Open, Reason: "load balancer health check"},
	"GET /ready":                       {Access: routecontract.Open, Reason: "readiness probe"},
	"GET /api/media/chat/{id}":         {Access: routecontract.OwnCredential, Reason: "signed, expiring media ticket"},
	"GET /api/users/{username}/avatar": {Access: routecontract.Open, Reason: "public profile image used in img tags"},
	"GET /api/users/{username}/cover":  {Access: routecontract.Open, Reason: "public profile image used in img tags"},
}

const contractSecret = "route-contract-secret"

func TestRouteContractRejectsMissingAndForgedSessions(t *testing.T) {
	routes, err := routecontract.Parse(".")
	if err != nil {
		t.Fatal(err)
	}
	mux := (&server{jwtSecret: contractSecret}).routes()
	routecontract.Check(t, mux, routes, routeExceptions, routecontract.BadBearers(t, contractSecret))
}

func TestRouteContractRejectsRevokedSessionsIntegration(t *testing.T) {
	db, rdb := routecontract.Integration(t)
	routes, err := routecontract.Parse(".")
	if err != nil {
		t.Fatal(err)
	}
	mux := (&server{db: db, redis: rdb, jwtSecret: contractSecret}).routes()
	routecontract.Check(t, mux, routes, routeExceptions, []routecontract.Bearer{routecontract.OrphanBearer(t, contractSecret)})
}
