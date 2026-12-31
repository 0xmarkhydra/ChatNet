---
document_id: ADR-0003
title: Server-Side Storage of AI Provider Keys
version: 1.0.2
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Server-Side Storage of AI Provider Keys

**Record type:** Project policy decision under [architecture constraint 5](../02-architecture/SYSTEM_ARCHITECTURE.md#8-ràng-buộc-kiến-trúc) and [REQ-AI-001/002](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-ai-001). The baseline documents no alternatives.

## Context

ChatNet uses external AI providers for text, interface bundles and call audio translation. Users receive Web, PWA, Desktop and Mobile bundles on their devices. Any embedded secret can be extracted.

## Decision

- Translation reads the provider, API key, base URL, model and authentication method from server configuration. Clients call only ChatNet APIs.
- Call keeps live translation provider keys on the server. Audio reaches the provider only after the speaker consents.
- Client bundles and responses must exclude provider keys.

## Alternatives

The baseline documents no alternatives, such as direct client calls with temporary keys. The architect must complete this section when confirming the ADR.

## Consequences

- All translation traffic passes through the backend, which must handle provider rate limits, latency and failures. If no provider is configured, report unavailability and never simulate successful translation.
- Retention, processing regions and provider terms depend on configuration and contracts. Source alone cannot establish them. See [TBD-04](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#81-quyết-định-mở-tbd).
- Scan build artifacts to verify that bundles contain no keys. The baseline includes server configuration. Artifact scanning remains pending ([TC-AI-001](../07-quality/ACCEPTANCE_CASES.md#tc-ai-001)).

## Evidence

- [Translation service](../../backend/cmd/translate/main.go)
- [AI and call translation privacy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md)

## Review triggers

Revisit if processing must move on device, the provider changes or the key issuance model changes.

## Change history

- 1.0.2 (2026-12-30) — Translated the document into English.

- 1.0.1 (2026-12-30) — Checked evidence links at `5e23db61`. Decision unchanged.
- 1.0.0 (2026-11-19) — Baseline draft.
