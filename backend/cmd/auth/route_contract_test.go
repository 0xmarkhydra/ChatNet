package main

import (
	"testing"

	"chatnet/internal/routecontract"
)

// SOCCO-230: every route found in this service's source must reject a
// missing, malformed, forged, expired or revoked session unless it is listed
// below with the credential it checks instead.
var routeExceptions = map[string]routecontract.Exception{
	"GET /health":                           {Access: routecontract.Open, Reason: "load balancer health check"},
	"POST /api/auth/login":                  {Access: routecontract.OwnCredential, Reason: "password login"},
	"POST /api/auth/2fa/verify":             {Access: routecontract.OwnCredential, Reason: "two-factor login ticket"},
	"GET /api/auth/username-available":      {Access: routecontract.Open, Reason: "sign-up name check, rate limited per IP"},
	"POST /api/auth/password/forgot":        {Access: routecontract.OwnCredential, Reason: "emails a reset code"},
	"POST /api/auth/password/reset":         {Access: routecontract.OwnCredential, Reason: "emailed reset code"},
	"POST /api/auth/logout":                 {Access: routecontract.OwnCredential, Reason: "refresh token"},
	"POST /api/auth/refresh":                {Access: routecontract.OwnCredential, Reason: "refresh token"},
	"POST /api/auth/register/start":         {Access: routecontract.OwnCredential, Reason: "sign-up, emails a code"},
	"POST /api/auth/register/resend":        {Access: routecontract.OwnCredential, Reason: "pending sign-up"},
	"POST /api/auth/register/verify":        {Access: routecontract.OwnCredential, Reason: "emailed code"},
	"POST /api/auth/email/start":            {Access: routecontract.OwnCredential, Reason: "email sign-in, emails a code"},
	"POST /api/auth/email/resend":           {Access: routecontract.OwnCredential, Reason: "pending email sign-in"},
	"POST /api/auth/email/verify":           {Access: routecontract.OwnCredential, Reason: "emailed code"},
	"POST /api/auth/sessions/list":          {Access: routecontract.OwnCredential, Reason: "refresh token"},
	"POST /api/auth/sessions/revoke":        {Access: routecontract.OwnCredential, Reason: "refresh token"},
	"POST /api/auth/sessions/revoke-others": {Access: routecontract.OwnCredential, Reason: "refresh token"},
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
