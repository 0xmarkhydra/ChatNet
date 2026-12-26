# Standard Auth scenario v1

Run `TestStandardAuthScenarioIntegration` against dedicated PostgreSQL and Redis
test instances. Logical identities are populated from scenario.json with unique
synthetic email addresses and generated passwords. No real users, secrets or
providers are used. The account table only stores verified emails; the
email-only account represents a registered account without a password.

The scenario uses the registered HTTP routes and real session middleware:
password login by email/username, indistinguishable invalid credentials,
independent device sessions, fixed-expiry refresh reuse (the existing contract),
foreign-session denial, second-factor enrollment and recovery consumption,
QR approval and single-use claim, password change with second factor and
revocation of other sessions/tickets, migration replay, fresh database and Redis
clients, refresh, logout and final exact account/session isolation. The fixture
stores no generated credentials in source or output. Live email, push, SMS,
and external identity services are out of scope.
