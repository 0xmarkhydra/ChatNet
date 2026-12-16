# Phase 1 SSE wire fixtures

`phase1.json` is the shared, synthetic input for Web and Flutter characterization. Use each `wire` value as UTF-8 bytes with no added BOM, newline or conversion. JSON escapes encode LF. `finish` describes normal end-of-input or an injected transport error after the wire. `observed` captures the current app behavior, not an API promise; `target` identifies decisions pending a later spec.

The [Chat SSE handler](../../backend/cmd/chat/main.go) and [AsyncAPI](../../docs/03-interfaces/realtime.asyncapi.json) are contract references. The fixtures include a named revoke frame with an empty object, heartbeat/comment traffic, ordered updates, and malformed JSON followed by valid traffic. No fixture uses live data or credentials.

- **Web:** the EventSource fake converts the predefined single-data-line fixture subset into browser-style events and exercises the production `useAppRealtime` hook. It is not a native EventSource parser/compliance test. The EOF/disconnect cases inject browser-style error/reopen callbacks with no wall-clock wait; these cases check reconnected signaling, no expiry, and transport close on unmount.
- **Flutter:** the consumer can inject UTF-8 bytes into the production stream reader. The synthetic reconnect notification is tested separately from the wire-originated `updateTypes`. The named revoke produces one terminal session notification and closes the Flutter stream without reconnecting. It is not dispatched as an ordinary update.
- **Scope:** this wire fixture does not prove storage isolation or release readiness. The Flutter session tests cover quarantined drafts, credential persistence, generation changes and sign-in behavior separately.
