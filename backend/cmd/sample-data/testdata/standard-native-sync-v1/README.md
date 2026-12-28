# Native cross-service synchronization
TestNativeSessionSynchronizationIntegration runs only when the existing
CHATNET_SAMPLE_AUTH_URL, CHATNET_SAMPLE_CHAT_URL and CHATNET_SAMPLE_FEED_URL
loopback endpoints point at isolated fixture services on the same test
database. It does not contact external providers. Uses unique synthetic
accounts, two independent owner sessions, one peer and outsider, and genuine
HTTP requests to Auth, Chat and Feed. Tests chat retry and edit receipt,
peer history/read cursor, public/private posts, idempotent repost and text
story, hidden viewers, exact records after migration replay and shared
session revocation across services. All fixture rows scoped by generated IDs.
Actual video bytes are covered by the separate standard Feed scenario, not
this native process test; no fake claim of media playback or live provider.
