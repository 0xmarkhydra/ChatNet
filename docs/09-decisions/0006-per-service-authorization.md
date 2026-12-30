---
document_id: ADR-0006
title: Per-Service Authorization and Gateway Routing
version: 1.0.2
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Per-Service Authorization and Gateway Routing

**Record type:** Policy decision under [product principles 1–3](../01-product/PRODUCT_OVERVIEW.md#5-nguyên-tắc-sản-phẩm) and [architecture constraints 1 and 3](../02-architecture/SYSTEM_ARCHITECTURE.md#8-ràng-buộc-kiến-trúc). The baseline documents no alternatives.

## Context

Requests can reach services through Gateway or directly over the internal network. UI state is untrusted. User blocking, call membership and media access policies span multiple services.

## Decision

- Each service enforces authentication and authorization in handlers and middleware. Gateway routing cannot replace authorization.
- Each affected service checks shared policies such as blocking and call membership.
- The server applies privacy settings when returning data, including direct API responses.
- Clients may hide features for usability. Hiding a feature provides no security control.

## Alternatives

Alternatives such as centralized Gateway authorization remain undocumented. The architect must complete this section when confirming the ADR.

## Consequences

- Classify each route by whether it validates only the JWT or also checks the server session. These checks differ ([REQ-AUTH-003, REQ-AUTH-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-003)).
- Cross-service blocking remains unverified at the baseline ([REQ-ID-008](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-id-008)).
- The same rule may exist in several places. Check policy changes across all services.

## Evidence

- [Authentication middleware](../../backend/internal/authx/jwt.go) and [session middleware](../../backend/internal/authx/session.go)
- [Gateway](../../backend/cmd/gateway/main.go)
- [Cross-service blocking policy](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md)
- [Threat model](../06-security/THREAT_MODEL.md)

## Review triggers

Revisit when adding services, splitting Chat or moving authorization into a shared component.

## Change history

- 1.0.2 (2026-12-30) — Translated the document into English.

- 1.0.1 (2026-12-30) — Checked evidence links at `5e23db61`. Decision unchanged.
- 1.0.0 (2026-11-19) — Baseline draft.
