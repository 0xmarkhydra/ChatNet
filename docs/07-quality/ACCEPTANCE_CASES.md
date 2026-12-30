---
document_id: QA-ACC-001
title: Acceptance Cases and Checkpoints
version: 1.1.0
status: Draft
owner: Quality Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# Acceptance Cases and Checkpoints

## Summary

Each SRS requirement has an independently observable checkpoint. The sync and scale cases describe target behavior, including capabilities that remain proposed.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [backend/cmd/chat/realtime.go:161](../../backend/cmd/chat/realtime.go#L161).

## 2. Execution conditions

Use disposable fixtures for A and B and an unrelated viewer C. Record account roles, build, provider configuration, network conditions and clean-up steps in the [test record](TEST_DOCUMENTATION.md). For API cases compare the response, stored state and other viewers. For clients capture presentation before and after reconciliation. Use synthetic secrets, media and balances. Require approval for conditional pilots. Leave an unmet precondition unexecuted.

Use the [traceability matrix](TRACEABILITY_MATRIX.md) to select the method and source for each checkpoint. Each result stands alone. A source inspection does not constitute a passing runtime test.

### TC-SYNC-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-sync-001"></a>AC-SYNC-001 · TC-SYNC-001 | [NFR-SYNC-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sync-001) | Delay a response for A. Sign out, sign in as B and release the response. No data from A appears in B's UI, cache or outgoing requests. | NOT RUN |

### TC-SYNC-002

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-sync-002"></a>AC-SYNC-002 · TC-SYNC-002 | [NFR-SYNC-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sync-002) | Load one object into two lists. Revoke access, deliver an older response and reopen offline. Remove all revoked projections from application memory and disk until access is granted again. | NOT RUN |

### TC-SYNC-003

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-sync-003"></a>AC-SYNC-003 · TC-SYNC-003 | [NFR-SYNC-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sync-003) | Deliver object v3 before v2 and list r8 before r7. Retain v3 and r8. Reverse two unversioned reads and accept only the current generation. | NOT RUN |

### TC-SYNC-004

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-sync-004"></a>AC-SYNC-004 · TC-SYNC-004 | [NFR-SYNC-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sync-004) | Disconnect, change room A and reconnect with a valid and then an expired cursor. A converges without duplicates. Do not reload unrelated room B. Advance the cursor only after the batch commits. | NOT RUN |

### TC-SYNC-005

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-sync-005"></a>AC-SYNC-005 · TC-SYNC-005 | [NFR-SYNC-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sync-005) | In a disposable environment stop the process between commit and publication. Restart and redeliver. Messages, membership, friendship, blocking and revocation converge without duplicate effects. | NOT RUN |

### TC-SCALE-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-scale-001"></a>AC-SCALE-001 · TC-SCALE-001 | [NFR-SCALE-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-scale-001) | Create more than two pages with tied sort keys. Check valid and oversized limits and invalid cursors. Enforce the server cap, return each authorized ID once and terminate on the last page. | NOT RUN |

### TC-NET-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-net-001"></a>AC-NET-001 · TC-NET-001 | [NFR-NET-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-net-001) | Measure compressed bytes, p95 and RAM for a cold read, unchanged read and single-object change under identical filters. Do not retransmit unchanged current objects. Record metadata separately. Budgets remain TBD-06. | NOT RUN |

### TC-AUTH-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-auth-001"></a>AC-AUTH-001 | [REQ-AUTH-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-001) | Verify email using the correct OTP for the active challenge. | NOT RUN |
| <a name="ac-auth-005"></a>AC-AUTH-005 | [REQ-AUTH-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-005) | Use two independent challenges with an incorrect and an expired OTP. Neither issues a session. | NOT RUN |
| <a name="ac-auth-002"></a>AC-AUTH-002 | [REQ-AUTH-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-002) | Sign in with correct and incorrect credentials. Only valid credentials create a session. | NOT RUN |
| <a name="ac-auth-006"></a>AC-AUTH-006 | [REQ-AUTH-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-006) | Compare an active and a revoked refresh token. Only the active token can be exchanged. | NOT RUN |
| <a name="ac-auth-007"></a>AC-AUTH-007 | [REQ-AUTH-007](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-007) | Sign out and attempt to refresh that session. The server refuses the refresh. | NOT RUN |
| <a name="ac-auth-003"></a>AC-AUTH-003 | [REQ-AUTH-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-003) | Request protected data with a valid, absent and invalid bearer. Only the valid bearer grants access. | NOT RUN |
| <a name="ac-auth-008"></a>AC-AUTH-008 | [REQ-AUTH-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-008) | Revoke a second session and present its unexpired bearer to a session-aware route. Verify rejection. Record JWT-only coverage separately. | NOT RUN |
| <a name="ac-auth-004"></a>AC-AUTH-004 | [REQ-AUTH-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-004) | Create multiple sessions for A and B. A's session list excludes B's sessions. | NOT RUN |
| <a name="ac-auth-009"></a>AC-AUTH-009 | [REQ-AUTH-009](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-009) | A cannot revoke B's session. Verify that B retains access. | NOT RUN |

### TC-CHAT-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-chat-001"></a>AC-CHAT-001 | [REQ-CHAT-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-001) | Create a direct conversation concurrently from A and B. Both receive the same ID. | NOT RUN |
| <a name="ac-chat-002"></a>AC-CHAT-002 | [REQ-CHAT-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-002) | Create a group with eligible users. Check the conversation type and the creator's role. | NOT RUN |
| <a name="ac-chat-008"></a>AC-CHAT-008 | [REQ-CHAT-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-008) | Try adding, changing roles and removing members with authorized and unauthorized roles. Refused operations leave membership unchanged. | NOT RUN |
| <a name="ac-chat-003"></a>AC-CHAT-003 | [REQ-CHAT-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-003) | Submit the same payload as a member and as an outsider. Only the authorized message persists. | NOT RUN |
| <a name="ac-chat-009"></a>AC-CHAT-009 | [REQ-CHAT-009](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-009) | Read the same conversation ID as member A and outsider C. Only A receives its content. | NOT RUN |
| <a name="ac-chat-010"></a>AC-CHAT-010 | [REQ-CHAT-010](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-010) | Edit a message as its author and as an unauthorized user. Only the permitted edit changes the content. | NOT RUN |
| <a name="ac-chat-011"></a>AC-CHAT-011 | [REQ-CHAT-011](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-011) | Attempt recall first as an unauthorized user, then as the authorized author. Only the latter removes visible content. | NOT RUN |
| <a name="ac-chat-004"></a>AC-CHAT-004 | [REQ-CHAT-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-004) | Send messages to rooms inside and outside A's scope. A's unread total only counts eligible unread messages. | NOT RUN |
| <a name="ac-chat-012"></a>AC-CHAT-012 | [REQ-CHAT-012](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-012) | Read one conversation and one channel. Only the chosen reader and scope advance. | NOT RUN |
| <a name="ac-chat-005"></a>AC-CHAT-005 | [REQ-CHAT-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-005) | Apply a reaction as member A and outsider C. Only A can change the reaction. | NOT RUN |
| <a name="ac-chat-013"></a>AC-CHAT-013 | [REQ-CHAT-013](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-013) | Pin and unpin with both roles. Only authorized operations change the pin state. | NOT RUN |
| <a name="ac-chat-006"></a>AC-CHAT-006 | [REQ-CHAT-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-006) | Open streams as group member A and outsider C. C receives no group payload when A sends a message. | NOT RUN |
| <a name="ac-chat-014"></a>AC-CHAT-014 | [REQ-CHAT-014](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-014) | Disconnect SSE, send a message and reconnect. The client converges with server history. | NOT RUN |
| <a name="ac-chat-007"></a>AC-CHAT-007 | [REQ-CHAT-007](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-007) | Create, edit and delete a channel using two roles. An insufficient role cannot change the channel. | NOT RUN |
| <a name="ac-chat-015"></a>AC-CHAT-015 | [REQ-CHAT-015](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-015) | Create and revoke invitations with two roles. Reject unauthorized changes. | NOT RUN |
| <a name="ac-chat-016"></a>AC-CHAT-016 | [REQ-CHAT-016](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-016) | Review the same join request with an insufficient role and then the correct role. Only the latter updates the request. | NOT RUN |

### TC-PRIV-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-id-001"></a>AC-ID-001 | [REQ-ID-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-001) | Hide a target account in discovery settings. Search from an unauthorized account and verify exclusion. | NOT RUN |
| <a name="ac-id-002"></a>AC-ID-002 | [REQ-ID-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-002) | Send a request between unrelated users. Exactly one pending relationship exists for the pair. | NOT RUN |
| <a name="ac-id-005"></a>AC-ID-005 | [REQ-ID-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-005) | Attempt acceptance as sender and then recipient. Only the recipient can establish the friendship. | NOT RUN |
| <a name="ac-id-006"></a>AC-ID-006 | [REQ-ID-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-006) | Cancel A's pending request. B cannot accept the cancelled request. | NOT RUN |
| <a name="ac-id-003"></a>AC-ID-003 | [REQ-ID-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-003) | A blocks B. A's block list includes B and the relationship with C stays unchanged. | NOT RUN |
| <a name="ac-id-007"></a>AC-ID-007 | [REQ-ID-007](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-007) | A reports B. Confirm the recorded author and target. | NOT RUN |
| <a name="ac-id-008"></a>AC-ID-008 | [REQ-ID-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-008) | Run the A/B/C blocking matrix across Chat, discovery, Feed, Calls and related events. Preserve C's authorized access. Record previously issued credentials and downloaded content separately. | NOT RUN |
| <a name="ac-id-004"></a>AC-ID-004 | [REQ-ID-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-004) | Set privacy controls and make a direct API request as an unauthorized user. Verify server-side filtering. | NOT RUN |
| <a name="ac-sec-001"></a>AC-SEC-001 | [NFR-SEC-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-sec-001) | Request a valid conversation ID as an outsider. The API must not expose content available to authorized members. | NOT RUN |

### TC-FEED-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-feed-001"></a>AC-FEED-001 | [REQ-FEED-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-001) | Compare owner, authorized viewer and outsider views of the same posts. Exclude unauthorized content from both lists and details. | NOT RUN |
| <a name="ac-feed-005"></a>AC-FEED-005 | [REQ-FEED-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-005) | Create posts with each supported audience and one invalid audience. Preserve valid choices and reject unsupported input. | NOT RUN |
| <a name="ac-feed-006"></a>AC-FEED-006 | [REQ-FEED-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-006) | Edit the same post as a non-owner and as the owner. The unauthorized edit leaves data unchanged. | NOT RUN |
| <a name="ac-feed-007"></a>AC-FEED-007 | [REQ-FEED-007](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-007) | Delete the same post as a non-owner and as the owner. The unauthorized operation preserves the post. | NOT RUN |
| <a name="ac-feed-002"></a>AC-FEED-002 | [REQ-FEED-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-002) | React as an eligible viewer and an unauthorized viewer. Only the eligible reaction changes state. | NOT RUN |
| <a name="ac-feed-008"></a>AC-FEED-008 | [REQ-FEED-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-008) | Comment using eligible and unauthorized accounts. Only the eligible comment appears. | NOT RUN |
| <a name="ac-feed-003"></a>AC-FEED-003 | [REQ-FEED-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-003) | Submit valid image and video Stories and a text-only payload. Accept both media cases and reject the unsupported text-only case. | NOT RUN |
| <a name="ac-feed-009"></a>AC-FEED-009 | [REQ-FEED-009](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-009) | Create active, expired and inaccessible Story fixtures. Only active, visible Stories appear. | NOT RUN |
| <a name="ac-feed-004"></a>AC-FEED-004 | [REQ-FEED-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-feed-004) | Review content as a regular user and a moderator. Only the moderator can change the decision. | NOT RUN |

### TC-CALL-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-call-001"></a>AC-CALL-001 | [REQ-CALL-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-call-001) | Create, join, decline, leave and end calls with appropriate roles and states. Reject an invalid transition without changing the active session. | NOT RUN |
| <a name="ac-call-002"></a>AC-CALL-002 | [REQ-CALL-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-call-002) | Request join credentials as a member and an outsider. Only the eligible participant receives credentials. | NOT RUN |
| <a name="ac-call-003"></a>AC-CALL-003 | [REQ-CALL-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-call-003) | Try missing consent, another speaker's consent and valid consent. Only the correct speaker and call scope allow translation. | NOT RUN |
| <a name="ac-call-004"></a>AC-CALL-004 | [REQ-CALL-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-call-004) | Use synthetic PCM and a mock provider. Record withdrawal acknowledgement, subsequent frames and stream closure. No new frame may reach the provider after acknowledgement. Reconnecting without consent must not reopen the provider stream. Exclude frames already sent. A two-second polling interval is not an acceptance threshold. | NOT RUN |

### TC-AI-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-ai-001"></a>AC-AI-001 | [REQ-AI-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-ai-001) | Build with a synthetic server-only sentinel. Verify it is absent from client artifacts. | NOT RUN |
| <a name="ac-ai-002"></a>AC-AI-002 | [REQ-AI-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-ai-002) | Simulate provider success and errors. Neither the sentinel nor sensitive raw provider errors may reach clients. | NOT RUN |

### TC-MKT-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-mkt-001"></a>AC-MKT-001 | [REQ-MKT-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-001) | Create a seller draft. Confirm ownership and exclusion from public listings. | NOT RUN |
| <a name="ac-mkt-005"></a>AC-MKT-005 | [REQ-MKT-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-005) | Attempt publication as a buyer and the eligible seller. Only the seller succeeds. | NOT RUN |
| <a name="ac-mkt-002"></a>AC-MKT-002 | [REQ-MKT-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-002) | Add and remove a cart line for A. B's cart remains unchanged. | NOT RUN |
| <a name="ac-mkt-006"></a>AC-MKT-006 | [REQ-MKT-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-006) | Check out a valid cart without payment configuration. Create a pending order request without charging, reserving stock or dispatching to a seller. | NOT RUN |
| <a name="ac-mkt-003"></a>AC-MKT-003 | [REQ-MKT-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-003) | Submit a client-supplied paid state. It cannot establish payment. | NOT RUN |
| <a name="ac-mkt-004"></a>AC-MKT-004 | [REQ-MKT-004](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-mkt-004) | On an approved pilot, try one permitted and one unlisted action. Only the permitted action can run with the required authorization. | NOT RUN |

### TC-ECON-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-econ-001"></a>AC-ECON-001 | [REQ-ECON-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-econ-001) | Review release flags, ledger approval and reconciliation evidence. Keep live transactions disabled if any required decision is missing. | NOT RUN |

### TC-MEDIA-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-priv-001"></a>AC-PRIV-001 | [NFR-PRIV-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-priv-001) | After blocking, verify that friendship ends and pending friend requests are cancelled, unblocking does not restore friendship, and earlier direct chat text stays readable while media and files remain subject to the block policy. After blocking or membership removal, check profile visibility and new requests for messages and files against policy. Distinguish already downloaded content from newly authorized access. | NOT RUN |

### TC-REL-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-rel-001"></a>AC-REL-001 | [NFR-REL-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-rel-001) | Suppress the acknowledgement and resend the same clientId and payload. Exactly one record exists and both responses identify it. | NOT RUN |
| <a name="ac-rel-002"></a>AC-REL-002 | [NFR-REL-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-rel-002) | Delay acknowledgement. Show delivery success only after server confirmation. | NOT RUN |

### TC-DATA-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-data-001"></a>AC-DATA-001 | [NFR-DATA-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-data-001) | Compare SQL execution order for a fresh QA database and an upgraded schema against the embedded sequence. | NOT RUN |
| <a name="ac-data-002"></a>AC-DATA-002 | [NFR-DATA-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-data-002) | Cause a controlled failure after the first step on a disposable database. Return an error and roll back the failed transaction. | NOT RUN |

### TC-ACC-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-acc-001"></a>AC-ACC-001 | [NFR-ACC-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-acc-001) | At 390×844 and 1440×900, Tab to Messages. Verify keyboard focus and a visible focus indicator. | NOT RUN |
| <a name="ac-acc-002"></a>AC-ACC-002 | [NFR-ACC-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-acc-002) | At both viewports inspect the Messages accessible name and description for 0, 1, 100 and back to 0 unread. Retain the label and announce the current level once. Remove stale counts at zero. | NOT RUN |
| <a name="ac-acc-003"></a>AC-ACC-003 | [NFR-ACC-003](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-acc-003) | Record WCAG 2.2 criteria 2.1.1, 2.4.7 and 4.1.2 by flow for login, navigation, reading, sending and primary Feed actions. Explain exclusions. The Messages button checks alone do not cover this matrix. | NOT RUN |

### TC-DESK-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-plat-001"></a>AC-PLAT-001 | [NFR-PLAT-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-plat-001) | Call the same IPC operation from trusted and untrusted frames in a QA build. The untrusted frame receives no privileged result. | NOT RUN |

### TC-OPS-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-obs-001"></a>AC-OBS-001 | [NFR-OBS-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-obs-001) | Trigger a synthetic staging error. Evidence identifies the release and failed component. | NOT RUN |
| <a name="ac-obs-002"></a>AC-OBS-002 | [NFR-OBS-002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-obs-002) | Include a synthetic sentinel in a simulated incident. Sanitized evidence must exclude it. | NOT RUN |

### TC-MAINT-001

| Checkpoint | Requirement | Procedure and expected result | Status |
|---|---|---|---|
| <a name="ac-maint-001"></a>AC-MAINT-001 | [NFR-MAINT-001](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#nfr-maint-001) | Run the same gate on the target and change revisions. No new finding exceeds the approved baseline. | NOT RUN |

<a name="baseline-regression-additions"></a>
## 3. Supplemental regression cases

These are candidate execution cases, not new SRS requirements or recorded results.

| ID | Scenario and expected result | Baseline evidence | Result |
|---|---|---|---|
| TC-TRAVEL-BASELINE | Owner and non-owner sessions: verify passport visibility, publishing through eligible posts, and consistency after reload; test private notes separately. | [Travel routes](../../backend/cmd/feed/travel_routes.go), [privacy integration](../../backend/cmd/feed/travel_privacy_integration_test.go) | NOT RUN |
| TC-CONTACTS-PRESENCE | Two sessions: refresh online friends after a presence event; isolate optimistic accept/decline results across users, including an individual failure. | [Presence tests](../../backend/cmd/chat/presence_test.go), [Flutter widget cases](../../mobile/test/contacts_screen_parity_test.dart) | NOT RUN |
| TC-CHAT-RECONCILE | Reconnect a Web client with a pending send and recover by its matching receipt without duplicate delivery. Switch sessions and verify old receipts do not clear a new user's queue. | [Outbox reconciliation tests](../../frontend/src/features/chat/hooks/useChatOutboxReceiptReconciliation.test.tsx), [reconnect tests](../../frontend/src/app/hooks/useAppRealtime.reconnect.test.tsx) | NOT RUN |

## Verification and limitations

Record actual results, defect IDs and redacted evidence against the tested revision. Device, integration and service acceptance: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Added separate acceptance criteria for each baseline requirement.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
- 1.0.2 (2026-12-25) — D-01: TC-PRIV-001 and AC-PRIV-001 preserve access to previous direct chat text after blocking.
- 1.0.3 (2026-12-26) — TC-PRIV-001: Blocking ends friendship and unblocking does not restore it.
