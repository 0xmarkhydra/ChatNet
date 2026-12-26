# Standard social event scenario v1

Reusable synthetic event regression data, using the six logical roles from
Feed/Story, Chat and Travel. Each run uses fresh database-generated IDs,
a unique city marker and event timestamps relative to the test clock.
Run only against explicit disposable PostgreSQL and Redis test services.

- Seven events: two public upcoming at the same timestamp, private group,
  invite-only, mixed audience, past, and cancelled.
- Thirteen non-owner RSVP assignments (going/interested/declined), repeated
  responses and transitions; exact visible counts for all six actor roles.
- Detail versus upcoming lists, one-item cursor pages and legacy lists;
  group ID only for members, rejection of invalid dates/audiences and
  unauthorized group creation/change/RSVP.
- Real notification invalidations and durable rows for event edits/cancel;
  no-op edit and cancel retry do not duplicate notices. Source-tagged
  notification reads, cursor pagination and retained read timestamp.
- Revoke a group member and an explicit invitation, verify detail/RSVP and
  inbox access changes; both block directions exclude recipients and counts.
  Reapply migrations in a new service/pool and compare durable identities,
  counts and notification history.

Run from backend:
`go test ./cmd/feed -run '^TestStandardEventScenarioIntegration$' -count=1 -v`.
Event, RSVP, edit, cancel and notification read use normal HTTP handlers;
SQL only establishes synthetic users/sessions/relationships, arranges the
cross-service revocation and checks scoped persisted records. The test cleans
only its own users/group. Redis is not flushed. No live push provider, no UI,
and no global scheduled reminder dispatch in this fixture; the dedicated
reminder integration test covers the worker separately.
