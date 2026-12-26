# Standard travel scenario v1

A small synthetic dataset for repeated backend regression tests. Logical actor
and resource keys are stable, but database IDs and UUIDs are fresh on each run.
It uses the same six roles as standard Feed/Story and Chat. No real bookings,
identity documents, providers, or production services are involved.

- Two trips (private and shared), two accepted collaborators, one pending
  invite, two block directions, two itinerary stages and three catalog places.
- Itinerary editor authorization, stale version rejection, repeated PUT,
  private/public passport scope, migration replay and offline cache invalidation.
- Four personal packing items across three users, exact packed state/order;
  two trip-linked journal entries with different visibility.
- Three documents: private synthetic PDF, shared metadata, collaborator-private
  metadata. Actual multipart upload and authorized download through local fake
  object storage. Revoke member and old file capability; delete test file.
- Three expenses in JPY, VND and USD with integer minor units, equal/custom
  shares, odd remainder, budget version conflict and exact persisted balances.
  Settlement pending, confirmation replay, cancellation replay, conflict, and
  debt preserved when access is revoked.
- Compare exact identities, amounts and content in offline package; 304 with
  matching ETag, 200 after update, private data and nonmember access denied.

Run from backend with explicitly disposable test PostgreSQL and Redis:
`go test ./cmd/feed -run '^TestStandardTravelScenarioIntegration$' -count=1 -v`.
The test creates uniquely named database users and cleans only these identities
and their document cleanup records. It does not flush Redis. All scenario
records are created by actual HTTP handlers; SQL only creates synthetic accounts,
sessions and the block graph, and verifies durable counts.
