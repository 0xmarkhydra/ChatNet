# Standard call scenario v1

Run TestStandardCallScenarioIntegration with dedicated PostgreSQL and Redis.
The manifest defines six synthetic participants, four conversations and four
calls. It uses registered HTTP routes with real fixture session records and
the cached session middleware. A generated signing key and a reserved .invalid
media URL support local credential issuance only, with no provider connection.

The expected lifecycle covers direct audio/video calls (answered, declined,
missed), group invitations and join/leave/end permissions, both block
directions, late membership, delivery of exact Redis call events, independent
translation settings and consent, callback reminder scope, history pagination
including equal timestamps, and migration replay with fresh clients. The
media room token is never printed or persisted by the fixture. Actual audio,
video, LiveKit worker delivery, and external translation/push are not tested by
this scenario. Native decline-message integration is a separate suite gate.
