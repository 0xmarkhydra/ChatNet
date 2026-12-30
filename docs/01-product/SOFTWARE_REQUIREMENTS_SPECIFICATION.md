---
document_id: REQ-SRS-001
title: ChatNet software requirements specification
version: 1.2.5
status: Draft
owner: Product and Engineering
baseline_commit: df711347df997560d1be2131dd4f02d898563f98
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29148:2018"
---

# ChatNet software requirements specification

## 1. Introduction

### 1.1 Purpose

This document states the software requirements of ChatNet at the commit recorded in the metadata. Product, Engineering, QA and Security use it as the basis for design, testing and acceptance. Its structure follows the SRS sections of ISO/IEC/IEEE 29148:2018, tailored per the [standards register](../00-governance/STANDARDS_REGISTER.md). Using this structure is not a certification or conformance claim.

### 1.2 Scope

**In scope:** Web/PWA is the primary scope. The Go backend comprises Gateway, Auth, Chat, Feed, Call and Translation. The renderer is shared with Electron Desktop. The Flutter app (iOS, Android) is being built to a release candidate under the owner's approval of 2026-12-22. The data sync requirements in section 7 apply to both Web/PWA and Flutter. Flutter-specific functional requirements have not been written yet; the UI design comes from `docs/design/ChatNet-Mobile.figcraft`.

**Out of baseline scope:** production E2EE and group/device rekey, distributed peer storage, AI seller assistance, real payments, a Point/Coin ledger, a signed Desktop update channel. These appear only as proposals or release limits. See the [product overview](PRODUCT_OVERVIEW.md#6-ngoài-phạm-vi-baseline) and the [feature status register](FEATURE_STATUS_REGISTER.md).

### 1.3 References

- [Product overview](PRODUCT_OVERVIEW.md), [use cases](USE_CASES.md), [feature status register](FEATURE_STATUS_REGISTER.md)
- [System context](../02-architecture/SYSTEM_CONTEXT.md), [system architecture](../02-architecture/SYSTEM_ARCHITECTURE.md)
- [API catalog](../03-interfaces/API_CATALOG.md), [realtime event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md), [error catalog](../03-interfaces/ERROR_CATALOG.md)
- [Standards register](../00-governance/STANDARDS_REGISTER.md), [glossary](../00-governance/TERMS_GLOSSARY.md)
- [Traceability matrix](../07-quality/TRACEABILITY_MATRIX.md), [acceptance cases](../07-quality/ACCEPTANCE_CASES.md), [V&V plan](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md)

### 1.4 Definitions used in this SRS

General terms are in the [glossary](../00-governance/TERMS_GLOSSARY.md). The table below defines phrases that recur in the requirement column, so that every requirement is tested with the same meaning.

| Phrase in a requirement | Meaning in this SRS |
|---|---|
| Authorized user, permitted caller | An authenticated account with an unrevoked session that meets every condition the operation applies: no block applies to the account pair involved; the role or membership required by the design section in the **Source / authority** column; the privacy settings of the target resource allow it. If the design section states no condition for an operation, that requirement is not yet testable and needs a condition before acceptance. |
| Valid (credentials, request, file, OTP, bearer) | Passes the format, size, expiry and state checks the server performs at the handling point listed in the [traceability matrix](../07-quality/TRACEABILITY_MATRIX.md). |
| Rejected | The server returns an HTTP error or closes the stream and does not change protected data. Specific codes follow the [error catalog](../03-interfaces/ERROR_CATALOG.md), which does not yet define stable codes for every endpoint. |
| Appropriate state, appropriate relationship | A state the state machine or business rule in the corresponding design section allows as a transition. |
| Source reconciled | The handling point was found in the source at the baseline. It does not mean run, accepted, deployed or approved by Product. |
| Not accepted / NOT RUN | No execution record exists that identifies commit/build, environment, command, result and evidence. |

### 1.5 Requirement conventions

- Each row in sections 6 and 7 is a mandatory requirement in the sense of "the system shall". The sentence in the **Testable requirement** column describes observable behavior.
- IDs are stable and never reused after removal. REQ prefixes functional requirements, NFR quality requirements.
- The **Source / authority** column separates rules derived from source, rules taken from policy, and proposals awaiting decision. Product and Engineering present functional requirements for review. For quality requirements, the discipline owner is named in the referenced document.
- The **Status at baseline** column records source reconciliation, not acceptance.
- Each ID links to its row in the [traceability matrix](../07-quality/TRACEABILITY_MATRIX.md) for source, symbols, verification method and checkpoint.

| Priority | Criterion in this draft |
|---|---|
| P0 | Do not recommend releasing the affected scope while the requirement fails, lacks evidence or has a release-blocking open decision. |
| P1 | Must be accepted if in release scope. If deferred, record the limit, affected scope and owner decision. |
| P2 | Improvement or proposal not mandatory for the baseline. Accepted only when brought into scope. |

The 36 IDs already in use are kept so references do not break. Each old ID keeps one primary meaning. Attached meanings received new IDs in the same group: AUTH-001/002/003/004 were split from AUTH-005–009, CHAT-002–007 from CHAT-008–016, ID-002/003 from ID-005–008, FEED-001/002/003 from FEED-005–009, CALL-003 from CALL-004, AI-001 from AI-002, MKT-001/002 from MKT-005/006, and REL-001, DATA-001, ACC-001, OBS-001 from the additional IDs of their groups. See the corresponding checkpoint for the specific behavior.

## 2. Overall description

### 2.1 Product perspective

ChatNet is a multilingual messaging platform combined with a social network. Clients call the API Gateway over HTTPS. The Gateway forwards requests to Auth, Chat, Feed, Call and Translation. The services use PostgreSQL for durable data, Redis for short-lived state and realtime, S3-compatible object storage for media and LiveKit for calls. System boundaries, external actors and data flows are in the [system context](../02-architecture/SYSTEM_CONTEXT.md).

### 2.2 Main functions

| Group | Location in this SRS |
|---|---|
| Authentication and sessions | Section 6, "Authentication and sessions" |
| Conversations, groups, channels, read state and realtime | Section 6, "Conversations and groups" |
| Identity, contacts, blocking, privacy | Section 6, "Identity and privacy" |
| Feed, comments, Stories, reports | Section 6, "Feed and Stories" |
| Calls and translation consent | Section 6, "Calls and translation consent" |
| AI provider key protection | Section 6, "AI provider keys" |
| Marketplace | Section 6, "Marketplace" |
| Point and Coin | Section 6, "Point and Coin" (release limit only) |

### 2.3 Users and stakeholder needs

The table below is derived from the stakeholder list in the [product overview](PRODUCT_OVERVIEW.md#4-stakeholder). These needs are **not yet confirmed by each stakeholder**. Their purpose is traceability from need to requirement.

| Stakeholder | Need | Related requirements |
|---|---|---|
| End user | Messages are neither lost nor duplicated. Account and private data are protected. The UI works with keyboard and screen reader. | REQ-AUTH-*, REQ-CHAT-*, REQ-ID-*, NFR-REL-*, NFR-PRIV-001, NFR-ACC-* |
| Group owner, moderator | Manage members, channels, invites, join requests, reports. | REQ-CHAT-007/008/015/016, REQ-FEED-004 |
| Product owner | Clear, testable scope, policy and release decisions. | Section 8 (open decisions), REQ-MKT-003/004, REQ-ECON-001 |
| Backend engineer | Server-side authorization, API contracts, data integrity. | REQ-AUTH-003/008, NFR-SEC-001, NFR-DATA-* |
| Client engineer | UI separated from policy, offline behavior, platform capabilities. | NFR-REL-002, NFR-PLAT-001, NFR-MAINT-001 |
| QA | Every requirement has a check point and reproducible evidence. | Section 8, [traceability matrix](../07-quality/TRACEABILITY_MATRIX.md) |
| Security reviewer | Trust boundaries, secrets, access revocation, abuse. | REQ-AI-*, REQ-CALL-003/004, NFR-SEC-001, NFR-PRIV-001 |
| Operator | Configuration, deployment, observability, recovery. | NFR-OBS-*, NFR-DATA-* |

### 2.4 Design constraints

- The server decides authorization. UI state does not replace server policy ([product principles 1–3](PRODUCT_OVERVIEW.md#5-nguyên-tắc-sản-phẩm)).
- AI provider keys live only on the server. Web and Desktop bundles contain no keys (REQ-AI-001/002).
- Durable data in PostgreSQL, short-lived state in Redis. Redis TTLs are not a durable authorization source.
- Web and PWA continue to ship and be maintained. Since 2026-12-22 the project owner has approved rebuilding the Flutter app for iOS and Android up to an RC. Store release and production deployment still need separate owner approval.
- Current stack: React 19, TypeScript, Vite on the frontend. Go, PostgreSQL, Redis on the backend. Details in the [system architecture](../02-architecture/SYSTEM_ARCHITECTURE.md#8-ràng-buộc-kiến-trúc).

### 2.5 Assumptions and dependencies

- External services (LiveKit, object storage, OneSignal, email, AI provider) are not in the source repository. Their contracts, availability and configuration must be verified per environment.
- Requirements marked "Source reconciled" assume the source at the baseline is the intended behavior. Source is no substitute for execution.
- The decisions in section 8 are release-blocking dependencies of the requirements listed with them.

## 3. External interface requirements

This SRS adds no new requirements in this section. The table only points to the contract documents and the applicable requirement IDs.

| Interface | Contract document | Applicable requirements |
|---|---|---|
| Web/PWA user interface | [Design and accessibility](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md), [Web/PWA](../05-clients/WEB_PWA.md) | NFR-ACC-001/002/003, NFR-REL-002 |
| HTTP API | [API catalog](../03-interfaces/API_CATALOG.md) (derived from source) and [OpenAPI](../03-interfaces/openapi.json). Coverage levels are recorded in those files. | REQ-AUTH-*, REQ-CHAT-*, REQ-ID-*, REQ-FEED-*, REQ-MKT-* |
| Realtime events (SSE) | [Event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md), scoped [AsyncAPI](../03-interfaces/realtime.asyncapi.json) | REQ-CHAT-006, REQ-CHAT-014 |
| Normalized data contract | [Data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md) | NFR-SYNC-*, NFR-SCALE-001, NFR-NET-001 |
| Errors | [Error catalog](../03-interfaces/ERROR_CATALOG.md) | Definition of "Rejected" in section 1.4 |
| External systems | [System context](../02-architecture/SYSTEM_CONTEXT.md#4-external-actors-and-systems) | REQ-CALL-002/003/004, REQ-AI-001/002, REQ-MKT-003 |
| Desktop bridge (IPC) | [Desktop Electron](../05-clients/DESKTOP_ELECTRON.md#3-trusted-renderer-boundary) | NFR-PLAT-001 |

## 4. Performance and service-level requirements

The baseline has **no quantitative requirements** for latency, throughput, availability, bandwidth, RPO or RTO. Qualitative scalability and sync requirements are in groups NFR-SYNC, NFR-SCALE and NFR-NET (section 7). Quantitative budgets are set only after the before/after measurement of the Contacts pilot (TBD-06). The owner has not set SLOs or retention (TBD-01 in section 8). No figures are published without measurement and an owner decision. The quality requirements in section 7 are qualitative and testable by observing behavior.

## 5. Standards and compliance constraints

The [standards register](../00-governance/STANDARDS_REGISTER.md) lists the reference standards. WCAG 2.2 and OWASP ASVS are target references, not conformance claims. NFR-ACC-003 requires a separate pass/fail per selected WCAG criterion.

## 6. Functional requirements

### Authentication and sessions

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-auth-001"></a>[REQ-AUTH-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-001) | P0 | Auth completes registration email verification only with a valid OTP. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#2-registration-and-verification) | Source reconciled, not accepted |
| <a name="req-auth-005"></a>[REQ-AUTH-005](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-005) | P0 | Auth issues no session when the OTP is wrong or expired. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#2-registration-and-verification) | Source reconciled, not accepted |
| <a name="req-auth-002"></a>[REQ-AUTH-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-002) | P0 | Auth issues a session when a verified user logs in with valid credentials. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle) | Source reconciled, not accepted |
| <a name="req-auth-006"></a>[REQ-AUTH-006](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-006) | P0 | Auth refreshes a session only while the refresh credential is valid. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle) | Source reconciled, not accepted |
| <a name="req-auth-007"></a>[REQ-AUTH-007](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-007) | P0 | Auth revokes the session named by a valid logout request. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle) | Source reconciled, not accepted |
| <a name="req-auth-003"></a>[REQ-AUTH-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-003) | P0 | Protected routes reject requests with a missing or invalid bearer. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#5-security-requirements) | Middleware present; each route must be classified |
| <a name="req-auth-008"></a>[REQ-AUTH-008](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-008) | P0 | Routes with server-side session checks reject the bearer of a revoked session. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#5-security-requirements) | Session check present; not applied to JWT-only routes |
| <a name="req-auth-004"></a>[REQ-AUTH-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-004) | P1 | The session list returns only sessions of the authenticated account. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle) | Source reconciled, not accepted |
| <a name="req-auth-009"></a>[REQ-AUTH-009](../07-quality/TRACEABILITY_MATRIX.md#trace-req-auth-009) | P1 | The session revocation API rejects operations on sessions of another account. | [Derived from source](../04-backend/AUTHENTICATION_AND_SESSIONS.md#3-login-and-session-lifecycle) | Source reconciled, not accepted |

### Conversations and groups

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-chat-001"></a>[REQ-CHAT-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-001) | P0 | The server creates at most one direct conversation per authorized pair. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="req-chat-002"></a>[REQ-CHAT-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-002) | P0 | An authorized user can create a group conversation. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#5-group-governance-and-channels) | Source reconciled, not accepted |
| <a name="req-chat-008"></a>[REQ-CHAT-008](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-008) | P0 | Group membership management succeeds only for a role with the matching permission. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#5-group-governance-and-channels) | Source reconciled, not accepted |
| <a name="req-chat-003"></a>[REQ-CHAT-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-003) | P0 | The server accepts new messages only from users allowed to send to that conversation or channel. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="req-chat-009"></a>[REQ-CHAT-009](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-009) | P0 | The message history API returns only content of conversations or channels the caller may read. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="req-chat-010"></a>[REQ-CHAT-010](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-010) | P0 | The message edit API rejects users not allowed to edit that message. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="req-chat-011"></a>[REQ-CHAT-011](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-011) | P0 | The message recall API rejects callers not allowed to recall that message. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="req-chat-004"></a>[REQ-CHAT-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-004) | P0 | The API returns the unread total for the authenticated account. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#3-read-state-and-unread-summaries) | Source reconciled, not accepted |
| <a name="req-chat-012"></a>[REQ-CHAT-012](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-012) | P0 | The API updates the read pointer in the reader's own conversation or channel. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#3-read-state-and-unread-summaries) | Source reconciled, not accepted |
| <a name="req-chat-005"></a>[REQ-CHAT-005](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-005) | P1 | A message reaction succeeds only when the caller may interact with that message. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#4-reactions-pins-and-shared-content) | Source reconciled, not accepted |
| <a name="req-chat-013"></a>[REQ-CHAT-013](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-013) | P1 | Pinning enforces the pin rules of the conversation type and the caller's permission. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#4-reactions-pins-and-shared-content) | Source reconciled, not accepted |
| <a name="req-chat-006"></a>[REQ-CHAT-006](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-006) | P0 | The server sends an SSE event only to sessions allowed to receive its content. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#7-realtime) | Source reconciled, not accepted |
| <a name="req-chat-014"></a>[REQ-CHAT-014](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-014) | P0 | After an SSE interruption, the client resynchronizes state from the server instead of assuming full replay. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#7-realtime) | SSE flow present; convergence not confirmed on a build |
| <a name="req-chat-007"></a>[REQ-CHAT-007](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-007) | P1 | Only permitted roles can manage channels in a group. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#5-group-governance-and-channels) | Source reconciled, not accepted |
| <a name="req-chat-015"></a>[REQ-CHAT-015](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-015) | P1 | Only permitted roles can manage group invites. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#5-group-governance-and-channels) | Source reconciled, not accepted |
| <a name="req-chat-016"></a>[REQ-CHAT-016](../07-quality/TRACEABILITY_MATRIX.md#trace-req-chat-016) | P1 | Only permitted roles can review group join requests. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#5-group-governance-and-channels) | Source reconciled, not accepted |

### Identity and privacy

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-id-001"></a>[REQ-ID-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-001) | P1 | People search returns an account only to searchers allowed by the target account's settings. | [Derived from source](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md#2-identity-and-authorization-principles) | Source reconciled, not accepted |
| <a name="req-id-002"></a>[REQ-ID-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-002) | P1 | An authorized sender can create a friend request when the relationship state allows it. | [Derived from source](../04-backend/IDENTITY_AND_CONTACTS.md#2-data-and-api-surface) | Source reconciled, not accepted |
| <a name="req-id-005"></a>[REQ-ID-005](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-005) | P1 | Only the recipient of a pending request can accept a friend request. | [Derived from source](../04-backend/IDENTITY_AND_CONTACTS.md#2-data-and-api-surface) | Source reconciled, not accepted |
| <a name="req-id-006"></a>[REQ-ID-006](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-006) | P1 | Cancelling or removing a connection changes only the calling user's relationship. | [Derived from source](../04-backend/IDENTITY_AND_CONTACTS.md#2-data-and-api-surface) | Source reconciled, not accepted |
| <a name="req-id-003"></a>[REQ-ID-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-003) | P0 | A valid block request creates a block for exactly that account pair. | [Derived from source](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md#3-block-semantics) | Source reconciled, not accepted |
| <a name="req-id-007"></a>[REQ-ID-007](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-007) | P0 | A user can submit a valid account report through the report API. | [Derived from source](../04-backend/IDENTITY_AND_CONTACTS.md#2-data-and-api-surface) | Source reconciled, not accepted |
| <a name="req-id-008"></a>[REQ-ID-008](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-008) | P0 | Every surface covered by the block policy restricts new operations between the blocked pair. | [Retained block policy](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md#3-block-semantics) | Guards present; cross-service not confirmed |
| <a name="req-id-004"></a>[REQ-ID-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-id-004) | P0 | The server enforces privacy settings when returning data, including direct API calls. | [Privacy policy](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md#2-identity-and-authorization-principles) | Settings and filtering present; not confirmed per surface |

### Feed and Stories

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-feed-001"></a>[REQ-FEED-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-001) | P1 | The Feed API applies the audience when returning posts to a viewer. | [Derived from source](../04-backend/SOCIAL_FEED.md#4-visibility-and-authorization) | Source reconciled, not accepted |
| <a name="req-feed-005"></a>[REQ-FEED-005](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-005) | P1 | An authorized user can create a post with a supported audience. | [Derived from source](../04-backend/SOCIAL_FEED.md#3-http-operations) | Source reconciled, not accepted |
| <a name="req-feed-006"></a>[REQ-FEED-006](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-006) | P1 | The post update API allows only users permitted to edit that post. | [Derived from source](../04-backend/SOCIAL_FEED.md#4-visibility-and-authorization) | Source reconciled, not accepted |
| <a name="req-feed-007"></a>[REQ-FEED-007](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-007) | P1 | The post delete API allows only users permitted to delete that post. | [Derived from source](../04-backend/SOCIAL_FEED.md#4-visibility-and-authorization) | Source reconciled, not accepted |
| <a name="req-feed-002"></a>[REQ-FEED-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-002) | P1 | An authorized viewer can change their own reaction on a post. | [Derived from source](../04-backend/SOCIAL_FEED.md#3-http-operations) | Source reconciled, not accepted |
| <a name="req-feed-008"></a>[REQ-FEED-008](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-008) | P1 | An authorized viewer can comment on a post. | [Derived from source](../04-backend/SOCIAL_FEED.md#3-http-operations) | Source reconciled, not accepted |
| <a name="req-feed-003"></a>[REQ-FEED-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-003) | P1 | The Story create API at the baseline requires exactly one valid image or video. | [Derived from source](../04-backend/SOCIAL_FEED.md#5-stories) | Source reconciled, not accepted |
| <a name="req-feed-009"></a>[REQ-FEED-009](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-009) | P1 | The Story list returns only active Stories the viewer may see. | [Derived from source](../04-backend/SOCIAL_FEED.md#5-stories) | Source reconciled, not accepted |
| <a name="req-feed-004"></a>[REQ-FEED-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-feed-004) | P0 | Permission to submit a Feed report does not grant permission to review reports. | [Derived from source](../04-backend/SOCIAL_FEED.md#6-moderation) | Source reconciled, not accepted |

### Calls and translation consent

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-call-001"></a>[REQ-CALL-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-call-001) | P0 | Each call lifecycle operation performs only the state transitions allowed for the current role. | [Derived from source](../04-backend/CALLS_AND_TRANSLATION.md#2-call-lifecycle) | Source reconciled, not accepted |
| <a name="req-call-002"></a>[REQ-CALL-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-call-002) | P0 | The server issues LiveKit credentials only to users allowed to join that call. | [Derived from source](../04-backend/CALLS_AND_TRANSLATION.md#3-livekit-integration) | Source reconciled, not accepted |
| <a name="req-call-003"></a>[REQ-CALL-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-call-003) | P0 | The server does not send a speaker's audio to the provider without valid consent for that call. | [Consent policy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md#4-consent-requirements) | Source reconciled, not accepted |
| <a name="req-call-004"></a>[REQ-CALL-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-call-004) | P0 | After consent is revoked, the translation stream stops sending that speaker's new audio to the provider. | [Consent policy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md#4-consent-requirements) | Design gap: consent is checked per tick, not per frame. Acceptance NOT RUN |

### AI provider keys

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-ai-001"></a>[REQ-AI-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-ai-001) | P0 | Web and Desktop bundles contain no AI provider key. | [Secrets policy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md#2-text-and-ui-translation) | Server configuration present; artifacts not scanned |
| <a name="req-ai-002"></a>[REQ-AI-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-ai-002) | P0 | Responses sent to the client contain no AI provider key. | [Secrets policy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md#2-text-and-ui-translation) | Server handling present; not all responses checked |

### Marketplace

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-mkt-001"></a>[REQ-MKT-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-001) | P1 | A seller can create a product draft owned by their account. | [Derived from source](../04-backend/MARKETPLACE.md#3-http-operations) | Source reconciled, not accepted |
| <a name="req-mkt-005"></a>[REQ-MKT-005](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-005) | P1 | Only the owner of an eligible draft can publish that product. | [Derived from source](../04-backend/MARKETPLACE.md#3-http-operations) | Source reconciled, not accepted |
| <a name="req-mkt-002"></a>[REQ-MKT-002](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-002) | P1 | The API lets buyers change their own cart lines. | [Derived from source](../04-backend/MARKETPLACE.md#4-transaction-and-validation-behavior) | Source reconciled, not accepted |
| <a name="req-mkt-006"></a>[REQ-MKT-006](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-006) | P1 | A valid checkout creates a pending order when no payment configuration exists. | [Derived from source](../04-backend/MARKETPLACE.md#5-payment-and-order-state-boundary) | Source reconciled, not accepted |
| <a name="req-mkt-003"></a>[REQ-MKT-003](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-003) | P0 | Paid status is confirmed only by an approved payment integration, never by the client. | [Payment decision not approved](../04-backend/MARKETPLACE.md#5-payment-and-order-state-boundary) | No real payment integration |
| <a name="req-mkt-004"></a>[REQ-MKT-004](../07-quality/TRACEABILITY_MATRIX.md#trace-req-mkt-004) | P2 | If an AI listing assistant is built, it performs only allowlisted operations. | [Product proposal](../04-backend/MARKETPLACE.md#6-ai-first-seller-workflow) | Proposal, no source |

### Point and Coin

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="req-econ-001"></a>[REQ-ECON-001](../07-quality/TRACEABILITY_MATRIX.md#trace-req-econ-001) | P0 | No Point/Coin transaction flow is enabled before a ledger and reconciliation are approved and verified. | [Open Product/Security decision](../04-backend/POINT_COIN_PRODUCT_SPEC.md#7-implementation-boundary) | Release limit, no ledger |

## 7. Quality requirements

### Access safety

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-sec-001"></a>[NFR-SEC-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sec-001) | P0 | Knowing a resource ID is not enough to read that resource's protected data. | [Security policy](../06-security/THREAT_MODEL.md#4-trust-boundaries-and-threats) | Source reconciled, not accepted |

### Access revocation

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-priv-001"></a>[NFR-PRIV-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-priv-001) | P0 | New requests through the app must be refused data once the corresponding access has been revoked. | [Security policy](../06-security/MEDIA_ACCESS_CONTROL.md#3-revocation-model) | Recheck present; not accepted on every surface |

### Message delivery reliability

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-rel-001"></a>[NFR-REL-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-rel-001) | P0 | Retrying a send with the same identifier and content after a lost ACK does not create a second message record. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Source reconciled, not accepted |
| <a name="nfr-rel-002"></a>[NFR-REL-002](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-rel-002) | P0 | The UI does not report a message as sent before the server confirms success. | [Derived from source](../04-backend/CHAT_AND_GROUPS.md#2-conversation-and-message-model) | Client send flow present; lost-ACK not accepted |

### Migration integrity

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-data-001"></a>[NFR-DATA-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-data-001) | P0 | The application runs migrations in the order declared by the baseline. | [Derived from source](../04-backend/DATABASE_MIGRATIONS.md#2-trình-tự-triển-khai-implemented) | Source reconciled, not accepted |
| <a name="nfr-data-002"></a>[NFR-DATA-002](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-data-002) | P0 | A failed migration leaves no partial transaction changes. | [Derived from source](../04-backend/DATABASE_MIGRATIONS.md#hiện-trạng-implemented) | Source reconciled, not accepted |

### Web and PWA accessibility

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-acc-001"></a>[NFR-ACC-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-acc-001) | P1 | The Web/PWA Messages button must be keyboard-focusable with a visible focus indicator. | [WCAG 2.2 criteria (2.1.1, 2.4.7)](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md#4-accessibility-baseline) | Navigation button present; focus not checked on a build |
| <a name="nfr-acc-002"></a>[NFR-ACC-002](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-acc-002) | P1 | The accessible name or description of the Messages button must convey the current unread state while keeping the Messages label. | [WCAG 2.2 criterion (4.1.2)](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md#4-accessibility-baseline) | Static gap: button name separate from badge, no accessible description of the unread count |
| <a name="nfr-acc-003"></a>[NFR-ACC-003](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-acc-003) | P1 | Web/PWA accessibility checks for main flows must record pass/fail per selected WCAG criterion. | [QA/WCAG plan](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md#4-accessibility-baseline) | Not checked against the matrix |

### Electron safety

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-plat-001"></a>[NFR-PLAT-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-plat-001) | P0 | Electron rejects IPC bridge requests for native capabilities from untrusted frames. | [Desktop policy](../05-clients/DESKTOP_ELECTRON.md#3-trusted-renderer-boundary) | Source reconciled, not accepted |

### Operational evidence

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-obs-001"></a>[NFR-OBS-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-obs-001) | P1 | Operational evidence links a test incident to the build and component involved. | [Operations criteria](../08-operations/DEPLOYMENT_AND_OPERATIONS.md#runbook) | Awaiting staging evidence |
| <a name="nfr-obs-002"></a>[NFR-OBS-002](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-obs-002) | P1 | Attached operational evidence discloses no keys, tokens or private content. | [Evidence redaction policy](../08-operations/DEPLOYMENT_AND_OPERATIONS.md#runbook) | Awaiting redacted evidence |

### Client data sync and consistency

Shared design sources: [ADR-0007](../09-decisions/0007-normalized-entity-contract.md), [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md), [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md). Applies to Web, PWA and Flutter.

ADR-0007–0009 and the data contract standard were approved on 2026-12-30. The Contacts pilot provides versioned, paginated snapshots and conditional reads. Client fixtures cover live snapshots, deltas and recovery. Physical-device and production measurements remain unverified. [Local measurements](../archive/quality/CONTACTS_PILOT_MEASUREMENTS.md) cover initial and unchanged reads and a changed full page. No quantitative budgets or full acceptance results are inferred.

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-sync-001"></a>[NFR-SYNC-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sync-001) | P0 | After logout or account switch, the client shows no data from the previous session, even when that session's responses arrive late. | Proposed, ADR-0007 item 6 | Session-scoped stores and focused isolation tests exist. Full application acceptance remains pending. |
| <a name="nfr-sync-002"></a>[NFR-SYNC-002](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sync-002) | P0 | When the server reports revoked access to an object, the client removes that object from every list and cache, including on disk. A late content event does not bring it back. | Proposed, data contract standard section 3 | Server replay rechecks current access. Complete client revocation and disk-cache acceptance remains pending. |
| <a name="nfr-sync-003"></a>[NFR-SYNC-003](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sync-003) | P1 | Data with an older version or revision does not overwrite newer data already shown. | Proposed, ADR-0007 item 4 | Web and Flutter live Contacts apply versioned deltas and reject stale generations. Focused tests cover session changes and revocation. |
| <a name="nfr-sync-004"></a>[NFR-SYNC-004](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sync-004) | P1 | After a realtime interruption, the client converges to server state and reloads only the affected scope. | Proposed, ADR-0008 | SSE supports cursor replay and resync. Focused Web and Flutter Contacts tests cover scoped recovery. Other domains remain outside this pilot. |
| <a name="nfr-sync-005"></a>[NFR-SYNC-005](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-sync-005) | P0 | Events in the must-deliver class (messages, group membership, friendships, blocks, access revocation) are not lost when the process stops between commit and publish. | Proposed, ADR-0008 | PostgreSQL outbox and Redis stream integration tests cover messages, membership and privacy changes. Full acceptance remains pending. |

### Scalability and bandwidth

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-scale-001"></a>[NFR-SCALE-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-scale-001) | P1 | New list routes return at most a server-defined number of items per page, with a cursor for the next page. | Proposed, [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md) | Contacts pilot supports capped cursor pages. Other routes remain outside this evidence. |
| <a name="nfr-net-001"></a>[NFR-NET-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-net-001) | P2 | Rereading unchanged data on an entity route does not resend objects the client already holds at the latest version. | Proposed, data contract standard section 5 | The live Contacts pilot returns 304 for unchanged data and a delta for one change. The first read is larger than legacy. See local measurements. |

### Maintainability

| ID | Priority | Testable requirement | Source / authority | Status at baseline |
|---|---|---|---|---|
| <a name="nfr-maint-001"></a>[NFR-MAINT-001](../07-quality/TRACEABILITY_MATRIX.md#trace-nfr-maint-001) | P1 | Frontend changes do not increase module boundary violations beyond the approved baseline. | [Architecture policy](../05-clients/FRONTEND_ARCHITECTURE.md#8-quality-controls) | Source reconciled, not accepted |

## 8. Verification and open decisions

[Each ID has a design, reconciled source, verification method and checkpoint](../07-quality/TRACEABILITY_MATRIX.md). The method (test, inspection, analysis, demonstration) is recorded per matrix row. All cases and checkpoints are **NOT RUN** for this document. The [API catalog](../03-interfaces/API_CATALOG.md) and [V&V plan](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md) give the corresponding details.

<a id="81-quyết-định-mở-tbd"></a>
### 8.1 Open decisions (TBD)

Owners in column 3 are proposals and not yet confirmed. No quantitative, compatibility or release commitment is published without measurements and an owner decision.

| ID | Open decision | Proposed owner | Affected requirements |
|---|---|---|---|
| TBD-01 | SLOs and retention (latency, availability, RPO, RTO, retention period) | Platform Engineering, Product | Section 4, NFR-OBS-001/002 |
| TBD-02 | Release platforms and per-platform test scope | Product, Release owner | NFR-PLAT-001, NFR-ACC-003 |
| TBD-03 | Production E2EE scope | Product, Security | [E2EE/MLS](../06-security/E2EE_MLS_STATUS.md). No REQ yet |
| TBD-04 | Speech translation provider terms | Product, Security | REQ-CALL-003, REQ-CALL-004 |
| TBD-05 | Payment model | Product, Security | REQ-MKT-003, REQ-ECON-001 |
| TBD-06 | p95, bytes-transferred and client RAM budgets after the Contacts measurement | Platform Engineering, Product | NFR-SCALE-001, NFR-NET-001 |
| TBD-07 | Resolved 2026-12-30 (ADR-0007, ADR-0008): official envelope; replay window 1,000 events or 24 hours per user; outbox for messages, group membership, friendships, blocks and access revocation | System Architecture | NFR-SYNC-003/004/005 |
| TBD-08 | Resolved 2026-12-30: durable offline storage only for Travel packs the user downloads; Contacts, conversations and messages are session-only cache; wider storage is reconsidered in phase C after measurement and a security review | Product, Security | NFR-SYNC-001/002 |

## Change history

- 1.2.4 (2026-12-30) — Recorded partial Contacts, SSE and entity SDK evidence. Full acceptance remains pending.

- 1.2.3 (2026-12-30) — Reconciled the approved ADR authority and Contacts pilot limitations; AGENT-188/189 evidence remains pending.
- 1.2.2 (2026-12-30) — Resolved TBD-07 and TBD-08 by delegation of the project owner.
- 1.2.1 (2026-12-30) — Translated to English. HTTP API row now points to the catalog and OpenAPI for coverage instead of a fixed count. Added the data contract row to section 3.
- 1.2.0 (2026-12-30) — Updated baseline to `5e23db61`. Brought Flutter RC into scope. Added NFR-SYNC-001…005, NFR-SCALE-001, NFR-NET-001 and TBD-06…08 per ADR-0007 to ADR-0009.
- 1.1.0 (2026-11-19) — Added the 29148 SRS sections: introduction, overall description, external interfaces, performance, standards. Defined "authorized", "valid", "rejected". Numbered sections and added the TBD table. No requirement IDs or content changed.
- 1.0.0 (2026-11-19) — Draft. Split compound requirements, kept old IDs, added source authority, priority criteria and separate checkpoints.
