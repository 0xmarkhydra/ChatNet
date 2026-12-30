---
document_id: SEC-OVW-001
title: Security Boundaries and Controls
version: 1.1.0
status: Draft
owner: Security Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: OWASP ASVS 5.0.0; ISO/IEC/IEEE 12207:2026
---

# Security Boundaries and Controls

## Summary

Evaluate session validity and authorization for the requested resource independently.

## 1. Scope and audience

Service owners, security reviewers and client developers. Source reference: [backend/internal/authx/session.go:47](../../backend/internal/authx/session.go#L47).

## 1.1.Security objectives

ChatNet security documentation covers:
- account identity, authentication and session revocation;
- server-side authorization for conversations, groups, feed and personal data;
- private media storage and bounded access capabilities;
- user privacy, blocking and abuse reporting;
- desktop privileged-process isolation;
- AI provider secret handling and consent for call audio processing;
- E2EE/MLS pilot limitations;
- secure build, deployment and release controls.

This is an architecture overview, not an independent security assessment or compliance certificate.

## 2. Principal controls present in source

| Area | Source evidence | Qualification |
|---|---|---|
| Authentication | Auth service, JWT and session middleware | Complete threat and configuration assessment not established |
| Session lifecycle | auth_sessions, refresh/logout/revoke operations, cached session middleware | Verify revocation across all connected clients and event streams |
| Rate limiting | shared ratelimit package and Auth limits | Need abuse-case coverage and production tuning |
| Authorization | Protected route middleware and handler-level checks | Cross-service consistency requires dedicated tests |
| Media access | S3 adapter, signed upload/media tickets and authenticated serving | Existing signed URLs and in-progress downloads have bounded revocation |
| Desktop isolation | Main/Preload bridge, trusted frame checks and safe URL policy | OS-specific packaged acceptance remains separate |
| Desktop credential storage | Electron safeStorage vault | Current implementation explicitly handles macOS and Windows |
| Notifications | Metadata-only native notification payload | External push content and platform privacy settings require acceptance |
| Call translation | Consent, one-time ticket, session/participant rechecks | Real provider and multi-device acceptance still required |
| E2EE | Feature-gated MLS pilot and key-package routes | Not production-wide E2EE |

## 3. Security boundaries

1. Client to Gateway: untrusted input and client state.
2. Gateway to service: routing boundary; service authorization remains mandatory.
3. Service to PostgreSQL/Redis: privileged backend data access.
4. Service to object storage: scoped upload/download and media authorization.
5. Electron renderer to Main: privileged IPC boundary.
6. Backend to AI, email, push and LiveKit providers: server-held credentials and external trust.
7. MLS clients to relay service: protocol data and key-package metadata; relay presence is not proof of correct endpoint key verification.

## 4. Security governance

Use OWASP ASVS 5.0.0 as a web/API verification reference, RFC 9420 for MLS protocol behavior and RFC 9846 for TLS 1.3 transport. Tailor controls to the actual deployment and threat model.

Security claims MUST identify:
- protected asset and attacker capability;
- enforcing control and source location;
- negative test or review evidence;
- residual limitation;
- environment and baseline commit.

## 5. Release-blocking unknowns

- Complete threat model and abuse-case signoff.
- Independent penetration test and dependency/supply-chain review.
- Production secret management and rotation evidence.
- Full block/privacy enforcement across every service and cache.
- Media retention/deletion and backup policy.
- E2EE key lifecycle, device recovery and group rekey acceptance.
- Signed Desktop distribution and updater/rollback verification.
- AI provider data processing, retention and contractual review.
- Production incident response, audit and recovery runbooks.

## 6. Related documents

- [Threat model](THREAT_MODEL.md)
- [Identity and privacy](IDENTITY_PRIVACY_AND_BLOCKING.md)
- [E2EE/MLS status](E2EE_MLS_STATUS.md)
- [Media access control](MEDIA_ACCESS_CONTROL.md)
- [AI/call translation privacy](AI_AND_CALL_TRANSLATION_PRIVACY.md)

## Travel Passport access boundary

[Feed travel reads and writes](../../backend/cmd/feed/travel_passport.go) use authenticated identity, enforce bilateral blocking on reads, and mark passport responses `no-store`. [Trips listing](../../backend/cmd/feed/travel_routes.go) additionally requires detail visibility for non-owner access and selects only explicitly shared rows for non-owners. Its authorization is in Feed, not a consequence of SPA routing. [Migration 028](../../backend/internal/database/migrations/028_travel_passport.sql) keys data by owner; these controls are source observations, not production privacy certification.

## Verification and limitations

Compare backend decisions with list, detail, media and event delivery. Escalate any cross-viewer disclosure before release. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence with source at commit 16071abb.
