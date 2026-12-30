---
document_id: SEC-E2EE-001
title: E2EE and MLS Status
version: 1.1.0
status: Draft
owner: Cryptography and Security Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: IETF RFC 9420
---

# E2EE and MLS Status

## Summary

The MLS relay has a separate enablement check. Evaluate encryption per supported conversation and device.

## 1. Scope and audience

Service owners, security reviewers and client developers. Source reference: [backend/cmd/chat/e2ee_mls.go:52](../../backend/cmd/chat/e2ee_mls.go#L52).

## 1.1.Current classification

The current source includes an opt-in, feature-gated MLS/E2EE pilot path. It is experimental and MUST NOT be described as production-wide end-to-end encryption.

The existence of the ts-mls package, noble cryptographic primitives, device registration endpoints or relay routes does not prove that every conversation, message, attachment, call or client platform is end-to-end encrypted.

## 2. Source components

- Frontend dependencies include ts-mls and noble cipher/hash packages.
- Auth exposes E2EE challenge, device registration/list/revocation and KeyPackage publish/claim routes.
- Chat exposes per-conversation E2EE status, event, consent and bootstrap routes.
- Call exposes a separate public-key/envelope path.
- Database migrations add E2EE devices, key packages, MLS relay events, KeyPackage attestation and pilot consent data.

## 3. Pilot boundary

The retained implementation plan describes a limited opt-in browser/Web pilot, with a feature gate and explicit user consent. The server relays protocol records and maintains account/device metadata; it must not be assumed to possess participant plaintext only because it stores relay events.

The pilot must be assessed separately for:
- direct conversations;
- group conversations;
- multiple devices per user;
- device addition and revocation;
- KeyPackage expiry and replenishment;
- attachment encryption and media preview;
- account recovery and lost-device recovery;
- call encryption, which is a separate protocol surface.

## 4. Known gaps

The historical implementation plan identifies unfinished or not yet production-accepted areas including:
- complete group membership change and rekey behavior;
- device revocation and stale device handling;
- key transparency and independent key verification;
- account/device recovery;
- attachment E2EE lifecycle;
- multi-device acceptance and real browser/device coverage;
- complete security review and production rollout criteria.

Recheck the current E2EE plan and tests before changing this list. Do not convert historical planned work into a current implementation claim.

## 5. Required security properties before production

1. Authenticated and independently verifiable device identity.
2. Safe KeyPackage lifecycle and replay protection.
3. Correct group epoch transitions and rekey on membership/device changes.
4. Verified key authenticity and transparency model.
5. Secure backup/recovery that does not silently weaken confidentiality.
6. Ciphertext-only server/media handling for the declared E2EE scope.
7. Explicit downgrade and mixed-client behavior.
8. Adversarial protocol review and independent cryptographic assessment.
9. Multi-device and membership-change regression suite.
10. Clear user-facing state showing when a conversation is or is not E2EE.

## 6. Protocol reference

IETF RFC 9420 defines Messaging Layer Security. The application must be reviewed against the actual RFC and library version, not merely against the name MLS. Call E2EE is separate from the chat MLS pilot and requires its own review.

## 7. Source of historical detail

The detailed implementation history and pilot plan remain in docs/E2EE_IMPLEMENTATION_MASTER_PLAN.md. This status document is the concise current summary and must be re-baselined with source/test evidence.

## Relationship to the baseline

The [Auth entrypoint](../../backend/cmd/auth/main.go) mounts device and KeyPackage operations; [Chat MLS relay source](../../backend/cmd/chat/e2ee_mls.go) implements the feature-specific message path. Neither the ordinary chat [outbox](../../frontend/src/features/chat/lib/chatOutbox.ts) nor SSE reconnect behavior is proof of MLS coverage. Review opt-in policy and client key lifecycle separately from transport reliability.

## Verification and limitations

Verify deployment flags, device membership and visible state. Limit claims to the tested pilot configuration. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence with source at commit 16071abb.
