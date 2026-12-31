---
document_id: ADR-0004
title: Multiple Go Services in One Container Behind Gateway
version: 1.0.4
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Multiple Go Services in One Container Behind Gateway

**Record type:** Retrospective. The decision follows from baseline source. The original rationale remains undocumented. The architect must confirm it before approval.

## Context

The backend monorepo contains shared packages and six Go entry points covering Gateway, Auth, Chat, Feed, Translation and Call. See [system architecture](../02-architecture/SYSTEM_ARCHITECTURE.md#4-ranh-giới-dịch-vụ) for service responsibilities.

## Recorded decision

- Each service builds as a separate binary. [Dockerfile.backend](../../Dockerfile.backend) compiles all six.
- [backend-run.sh](../../backend-run.sh) starts Auth, Chat, Feed, Translation and Call on ports 8081–8085 respectively, then Gateway on port 8080 in one container. Gateway proxies requests over `127.0.0.1`.
- Marketplace is a subdomain within Feed.
- Chat owns conversations, groups, identity and relationships, privacy, media and SSE.
- Gateway handles routing only. Each service enforces authorization (see [ADR-0006](0006-per-service-authorization.md)).

## Alternatives

Alternatives remain undocumented. The Git history review on 2026-11-19 found the following evidence.

- Commit `bb015c4` (2026-10-01, "feat: add ChatNet media uploads and polish mobile UI") introduced both `backend-run.sh` and `Dockerfile.backend`. The message gives no reason for sharing one container.
- Later Railway commits such as `b44922a` and `1a42d31` address build quality gates only. They provide no topology rationale.

Leave the original rationale and alternatives such as one container per service for the architect to confirm.

## Observed consequences

- Logical and deployment boundaries differ. Six binaries alone cannot establish independent deployment or scaling.
- The runner exits with a nonzero status when a child process stops. Automatic restart depends on the deployment platform.
- Gateway routes are maintained manually. A script found no discrepancies on 2026-11-19 ([verification record](../03-interfaces/CONTRACT_GOVERNANCE.md#51-bản-ghi-lịch-sử-openapi-020-không-áp-dụng-cho-rebaseline-16071abb)). CI lacked an automated check at that review.
- Chat is a large service. Splitting it or changing domain boundaries requires a new ADR and compatibility plan.

## Evidence

- [Gateway](../../backend/cmd/gateway/main.go) (default upstream URLs on ports 8081–8085)
- [backend-run.sh](../../backend-run.sh), [Dockerfile.backend](../../Dockerfile.backend)
- [Deployment architecture](../02-architecture/DEPLOYMENT_ARCHITECTURE.md#3-container-backend-nhiều-tiến-trình)

## Review triggers

Revisit when services need independent scaling or restarts, when defining SLOs ([TBD-01](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#81-quyết-định-mở-tbd)) or when splitting Chat.

## Change history

- 1.0.4 (2026-12-30) — Translated the document into English.

- 1.0.3 (2026-12-30) — Checked at `5e23db61`. Source also includes per-service images. See DEPLOYMENT_ARCHITECTURE section 4.
- 1.0.2 (2026-11-19) — Updated Gateway route verification results.
- 1.0.1 (2026-11-19) — Added commit provenance under Alternatives.
- 1.0.0 (2026-11-19) — Retrospective baseline draft.
