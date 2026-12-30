# ChatNet documentation

This collection describes [baseline `a868c2c7`](00-governance/BASELINE_AND_CHANGE_CONTROL.md) based on `sub-main`. Documents awaiting verification retain earlier baselines in their front matter. Check each document’s header and the [approval register](00-governance/APPROVAL_REGISTER.md) for status. See [document control](00-governance/DOCUMENT_CONTROL.md#8-tài-liệu-bắt-buộc-theo-giai-đoạn-phát-triển) for writing rules and required documents per feature.

**Quick start** — [Local development](08-operations/LOCAL_DEVELOPMENT.md) · [Architecture](02-architecture/SYSTEM_ARCHITECTURE.md) · [API](03-interfaces/API_CATALOG.md) · [Feature status](01-product/FEATURE_STATUS_REGISTER.md)

For implementation, start with [AGENTS.md](../AGENTS.md) and read the rules and contracts for the affected area. The index is navigation, not a mandatory reading checklist. Draft specifications require the recorded approval before they establish new requirements; [archive](archive/README.md) is optional historical evidence.

## Documentation index

| Area | Documents by task |
|---|---|
| 00 · Governance | [Document control](00-governance/DOCUMENT_CONTROL.md), [approval register and document list](00-governance/APPROVAL_REGISTER.md), [reference standards](00-governance/STANDARDS_REGISTER.md), [glossary](00-governance/TERMS_GLOSSARY.md) |
| 01 · Product | [Overview](01-product/PRODUCT_OVERVIEW.md), [software requirements specification (SRS)](01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md), [use cases](01-product/USE_CASES.md), [domain business analysis](01-product/DOMAIN_BUSINESS_ANALYSIS.md) |
| 02 · Architecture | [System architecture](02-architecture/SYSTEM_ARCHITECTURE.md), [system context](02-architecture/SYSTEM_CONTEXT.md), [data architecture](02-architecture/DATA_ARCHITECTURE.md), [deployment model](02-architecture/DEPLOYMENT_ARCHITECTURE.md) |
| 03 · Service interfaces | [Contract governance](03-interfaces/CONTRACT_GOVERNANCE.md), [data contract standard](03-interfaces/DATA_CONTRACT_STANDARD.md), [OpenAPI](03-interfaces/openapi.json), [realtime catalog](03-interfaces/REALTIME_EVENT_CATALOG.md), [AsyncAPI](03-interfaces/realtime.asyncapi.json) |
| 04 · Backend | [Service overview](04-backend/BACKEND_OVERVIEW.md), [database schema](04-backend/DATABASE_SCHEMA.md), [migrations](04-backend/DATABASE_MIGRATIONS.md) |
| 05 · Clients | [Frontend architecture](05-clients/FRONTEND_ARCHITECTURE.md), [Web/PWA](05-clients/WEB_PWA.md), [Electron](05-clients/DESKTOP_ELECTRON.md), [Flutter](05-clients/MOBILE_FLUTTER.md), [design and accessibility](05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md) |
| 06 · Security | [Security overview](06-security/SECURITY_OVERVIEW.md), [threat model](06-security/THREAT_MODEL.md), [E2EE/MLS](06-security/E2EE_MLS_STATUS.md), [media access](06-security/MEDIA_ACCESS_CONTROL.md) |
| 07 · Testing and acceptance | [QA plan](07-quality/QUALITY_ASSURANCE_PLAN.md), [test strategy](07-quality/TEST_STRATEGY.md), [test command catalog](07-quality/TEST_CATALOG.md), [test records](07-quality/TEST_DOCUMENTATION.md), [CI gates](07-quality/CI_QUALITY_GATES.md) |
| 08 · Operations | [Operations index](08-operations/README.md) — local development, environments, runbooks, releases, rollback and maintenance |
| 09 · Architecture decisions | [ADR index](09-decisions/README.md) |

## Final review

Read the [handoff record](07-quality/VERIFICATION_AND_VALIDATION_PLAN.md#bàn-giao-review-tài-liệu), then follow the [SRS](01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md), [traceability matrix](07-quality/TRACEABILITY_MATRIX.md) and [acceptance cases](07-quality/ACCEPTANCE_CASES.md) in order.

## Interpreting status

- Document review and product acceptance are separate. Record **PASS** only for a run with a version, environment and evidence. See [status conventions](00-governance/DOCUMENT_CONTROL.md#3-trạng-thái).
- See [contract governance](03-interfaces/CONTRACT_GOVERNANCE.md) and the [API catalog](03-interfaces/API_CATALOG.md) for OpenAPI and AsyncAPI coverage. Route counts alone cannot establish contract coverage.
- Check implementation against source and tests at each document’s baseline. Proposals, engineering guidance and release results have separate scopes.

## Engineering guidance and legacy records

- [Active engineering guidance](00-governance/LEGACY_DOCUMENT_REGISTER.md#3-platform-and-engineering-documents) — frontend, UI and editing coordination rules.
- [Archive index](archive/README.md) · [Legacy documents and successors](00-governance/LEGACY_DOCUMENT_REGISTER.md).
- [Product and architecture proposals](proposals/README.md) — distinguish proposals from current behavior and acceptance results.
