# Standard chat scenario v1

A small reproducible backend fixture with the same six logical actor roles as
the standard Feed/Story scenario. It creates unique synthetic PostgreSQL users
and uses their generated IDs for Redis channels. It is not a demo or production
seed; it deletes only its own conversations and users. Redis is never flushed.

- Direct conversation plus group, general/public/private channels.
- Twelve initial messages (Vietnamese/Unicode/emoji, links, replies, silent
  send, PNG and MP4); one message after history clear. Reuses the small
  synthetic feed assets, serving actual bytes via a local storage fixture.
- Exact audience matrix, including both directions of block, outsider denial
  and excluded private members. Each initial send must fan out exactly once
  to authorized users, and every replay must fan out zero times.
- Reconnect via new PostgreSQL pool, migration replay, identical message IDs,
  conflict on changed request, no duplicate messages or attachments.
- Full history with two-message cursor pages, search/shared-media denial,
  channel read isolation, direct read receipt, private capability revocation,
  old-history clear scoped to one actor and new-message catch-up.
- PostgreSQL and Redis are real disposable test services; local S3-compatible
  HTTP only for HEAD/GET/range. No provider-live calls, upload UI, or app UI.

Run from backend with explicit disposable test PostgreSQL and Redis:
`go test ./cmd/chat -run '^TestStandardChatScenarioIntegration$' -count=1 -v`.
