# Standard feed scenario v1

A small, synthetic, reproducible fixture, independent of large-volume tests.
Use it for contract and regression tests, not as production/demo account data.
The JSON manifest contains stable logical keys, six actors, graph relations and
expected audiences. Database IDs are assigned by PostgreSQL, not hardcoded.

| Area | Cases |
|---|---|
| Account relationships | Owner, accepted friend, pending stranger, two block directions, community member |
| Posts | 12 originals: text, public/friends/private, image, video, mixed attachments, community, archived, moderated |
| Reposts | Quick, quote, duplicate quick, archived source |
| Stories | Text, PNG, MP4, expired, removed; modern and legacy clients; hidden viewers |
| Interactions | Unicode comment/reply, reactions, saved post, repeated view, like |
| Negative cases | Missing location/object, foreign storage reference, private repost, blocked writes, nonmember community |
| Consistency | Idempotency receipts and row counts, video pagination, signed story media bytes and access after revocation |

Run from backend with an **explicit disposable** PostgreSQL database:
`go test ./cmd/feed -run '^TestStandardFeedScenarioIntegration$' -count=1 -v`.
The test creates a unique migrated schema and drops only that schema. No
production database, external provider, real credentials, or Redis keys are
used. HTTP handlers create posts/stories/reposts/interactions; SQL arranges
the actor graph and moderation/expiry states. JWT and media signing use
synthetic credentials and an in-process storage server. This scenario tests
feed contracts, not Redis rate limits or upload transport (other suites do).
Media are original synthetic patterns: 160x90 RGB PNG and 1-second silent
H.264 MP4. The storage fixture serves actual bytes using HEAD/GET and ranges.
