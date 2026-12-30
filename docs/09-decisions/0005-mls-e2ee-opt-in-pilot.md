---
document_id: ADR-0005
title: Opt-In MLS E2EE Pilot Disabled by Default
version: 1.0.2
status: Draft
owner: Cryptography and Security Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022; IETF RFC 9420"
---

# Opt-In MLS E2EE Pilot Disabled by Default

**Record type:** Existing decision recorded in [E2EE/MLS status](../06-security/E2EE_MLS_STATUS.md) and the [E2EE plan](../archive/features/E2EE_IMPLEMENTATION_MASTER_PLAN.md). The baseline gives no rationale for choosing MLS over other protocols.

## Context

The product aims to offer end-to-end encrypted chat. Production requires KeyPackage lifecycle management, group epoch transitions, device revocation, account recovery and attachment encryption. Most remain incomplete or await acceptance ([E2EE status sections 4–5](../06-security/E2EE_MLS_STATUS.md#4-known-gaps)).

## Recorded decision

- Use MLS under IETF RFC 9420 with the `ts-mls` client library.
- The current pilot requires a feature gate and explicit user consent. The pilot plan covers direct chat with one browser device per account.
- The server relays protocol records and retains account and device metadata.
- Call encryption uses a separate protocol outside the chat pilot.
- Never describe the pilot as system-wide E2EE.

## Alternatives

Alternatives remain undocumented. The architect must complete this section when confirming the ADR.

## Consequences

- Show encryption status for each conversation. MLS code or device routes alone cannot establish E2EE.
- Production E2EE scope remains open ([TBD-03](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#81-quyết-định-mở-tbd)).
- The [V&V plan](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md#6-độc-lập) requires an independent cryptographic review before expansion.
- Audio translation sends audio to a provider after consent and falls outside the E2EE boundary ([translation privacy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md)).

## Evidence

- [E2EE/MLS status](../06-security/E2EE_MLS_STATUS.md)
- [Historical E2EE implementation plan](../archive/features/E2EE_IMPLEMENTATION_MASTER_PLAN.md)
- Device and KeyPackage routes in [Auth](../../backend/cmd/auth/main.go)

## Review triggers

Revisit when expanding to groups, multiple devices, attachments or calls, or when independent cryptographic review results become available.

## Change history

- 1.0.2 (2026-12-30) — Translated the document into English.

- 1.0.1 (2026-12-30) — Checked evidence links at `5e23db61`. Decision unchanged.
- 1.0.0 (2026-11-19) — Baseline draft.
