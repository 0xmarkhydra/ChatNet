# Standard safety scenario v1

Run TestStandardSafetyScenarioIntegration against dedicated PostgreSQL and
Redis. The six identities, friend relationships, permissions, and arbitrary
synthetic ocean-coordinate values are for testing only. No real location,
person, emergency dispatch or external push/SMS/email service is involved.

The registered HTTP routes exercise invitation/version/cap, limited consent,
safe/help idempotence, privacy of alert notifications, live location snapshot
and update throttling, newly accepted contact exclusion during an existing
share, exact persisted data across migration replay and new connections,
revocation/re-consent, blocking both ways, stop, expiry and source-session
revocation. Actual Redis delivery to each synthetic user's inbox is checked.
Push is intentionally unconfigured; durable in-app records remain accessible
only to authorized recipients. The full backend suite separately exercises
the feed safety inbox and mocked provider transport.
