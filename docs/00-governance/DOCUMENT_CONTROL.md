---
document_id: GOV-DOC-001
title: Document Control
version: 2.0.2
status: Draft
owner: Engineering Governance
baseline_commit: a4d8a94e1c583b7a14ffa3b5d0e1666eb9455af8
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 15289:2019; ISO/IEC/IEEE 12207:2026; IEEE 730-2026"
---

# Document Control

## Summary

Each controlled document has a stable ID, owner, source commit and status. Distinguish agreed requirements, observed source behavior and execution evidence. Each new feature must meet the documentation requirements in section 8 before passing the corresponding gate. Use the [document template](DOCUMENT_TEMPLATE.md).

## 1. Scope and audience

This policy covers product requirements, architecture descriptions, interface contracts, backend and client design, security, quality assurance, operations, runbooks and ADRs under `docs/`. It also covers the root `README.md` when used as an entry point. Historical handoffs, test logs, issue descriptions and proposals do not establish requirements.

The audience includes all authors and reviewers, including automated agents.

The structure follows the information items in ISO/IEC/IEEE 15289, the lifecycle processes in ISO/IEC/IEEE 12207 and IEEE 730. This project policy neither reproduces those standards nor claims certification.

## 2. Document identification

Each specification, policy, plan, runbook or decision MUST include the following front matter.

| Field | Meaning |
|---|---|
| `document_id` | Stable ID such as `ARC-SYS-001` |
| `title` | Document title |
| `version` | `MAJOR.MINOR.PATCH`. Increment MAJOR for rewrites or scope changes, MINOR for additions and PATCH for small corrections. |
| `status` | Draft, In Review, Approved, Superseded, Archived |
| `owner` | Accountable discipline |
| `baseline_commit` | Source commit used to establish implementation facts |
| `last_updated` | Date of the latest content change |
| `normative_basis` | Applicable standards and policies from the [standards register](STANDARDS_REGISTER.md) |

Document ID prefixes

| Prefix | Discipline |
|---|---|
| GOV | Governance and document control |
| PRD / REQ / UC / BA | Product, requirements, use cases and business analysis |
| ARC / ADR | Architecture and decisions |
| API / EVT | HTTP APIs, data contracts and asynchronous events |
| BE / DB | Backend and data |
| WEB / DESK / MOB / UX | Client platforms and user experience |
| SEC / PRIV | Security and privacy |
| QA / TC / VV | Quality, test cases and V&V |
| OPS / REL | Operations and releases |

Keep IDs stable across file renames. Never reuse retired IDs.

### 2.1 Exceptions

| File type | Rule |
|---|---|
| Navigation-only `README.md` | Front matter is optional. Link to controlled documents. |
| OpenAPI, AsyncAPI | Use the format’s `info` and `x-source-baseline` fields. [CONTRACT_GOVERNANCE](../03-interfaces/CONTRACT_GOVERNANCE.md) defines ownership and scope. |
| Archives and historical handoffs | Preserve content. Classify records in the [legacy document register](LEGACY_DOCUMENT_REGISTER.md). |
| Engineering guidance under `docs/engineering/` | Retain the original format. When incorporating guidance into the numbered collection, add complete front matter to the successor and record the relationship in the legacy register. |

<a id="3-trạng-thái"></a>

## 3. Status

| Document status | Meaning |
|---|---|
| Draft | Written and awaiting approval as an authoritative source |
| In Review | Submitted for review |
| Approved | Explicit owner approval with name and date in the [approval register](APPROVAL_REGISTER.md) |
| Superseded | Replaced by a named successor |
| Archived | Retained for historical reference only |

Authors MUST record implementation status separately from document status. Use Implemented, Partially Implemented, Experimental/Pilot, Proposed, Blocked, Not Implemented, Tested, Deployed or Production Ready only with source or execution evidence.

## 4. Normative language

Uppercase MUST, MUST NOT, REQUIRED, SHOULD, SHOULD NOT, MAY and OPTIONAL carry the meanings defined in RFC 2119 and RFC 8174. Recommendations alone do not establish implementation.

Each requirement MUST have a unique ID, express one testable obligation, trace to design, code or tests, specify priority and verification method, and identify its source or decision authority.

## 5. Writing and review rules

1. Write in English; keep identifiers verbatim. Preserve protocol names, source symbols and standard names.
2. Give each file one discipline and one primary purpose. Split files when audiences or update frequencies differ.
3. Use a consistent structure with Summary, 1. Scope and audience, subject sections, Verification and limitations, and Change history.
4. Use relative repository links and stable source paths. Avoid machine-specific absolute paths except in local setup instructions.
5. Distinguish verified facts, product decisions, proposals, assumptions and open questions.
6. Implementation claims MUST cite `file:line` or a symbol at the baseline. Test claims MUST identify the test and its evidence.
7. Exclude keys, tokens, real user data and unsanitized logs.
8. Design intent alone cannot establish security properties. Record limitations and residual risks.
9. Never invent measurements. Use NOT RUN or TBD for missing measurements.
10. Preserve old handoffs as evidence. Document successors without changing historical results.

## 6. Change control

Each documentation change SHOULD record its rationale, affected requirement, architecture, API and test IDs, source commit or decision, compatibility and migration effects, reviewer and review status.

Changes to product behavior, security policy, API compatibility, financial rules or production operations require a decision by the responsible owner. Documentation alone grants no authority to implement, deploy, delete data or perform financial operations.

Follow [BASELINE_AND_CHANGE_CONTROL](BASELINE_AND_CHANGE_CONTROL.md) when changing the baseline.

## 7. Review checklist

- [ ] The document includes an ID and front matter or qualifies under section 2.1.
- [ ] Scope, audience and status are clear.
- [ ] Facts cite `file:line` at the stated baseline.
- [ ] Proposals are distinct from implemented behavior.
- [ ] Requirements are testable and traceable.
- [ ] Links work.
- [ ] No sensitive values or personal data appear.
- [ ] The reviewer and review status are recorded.

<a id="8-tài-liệu-bắt-buộc-theo-giai-đoạn-phát-triển"></a>

## 8. Required documents by development stage

Apply these requirements to every new feature or behavior change. A stage is complete only when all required documents exist and the gate passes.

| Stage (ISO/IEC/IEEE 12207) | Documents to create or update | Gate |
|---|---|---|
| Concept and needs | Entry in [FEATURE_STATUS_REGISTER](../01-product/FEATURE_STATUS_REGISTER.md). Proposal under `docs/proposals/` for product scope changes. | Owner agrees to scope |
| Requirements analysis | REQ/NFR in the [SRS](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md). Record actors, rules, data lifecycle and visibility in [domain business analysis](../01-product/DOMAIN_BUSINESS_ANALYSIS.md). Add use cases for new flows and mobile designs in `docs/design/ChatNet-Mobile.figcraft`. | Each requirement has an ID, priority and acceptance criteria |
| Architecture design | Classify data as Has/Object/State/Sync under the [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md). Record architectural decisions in ADRs. Update [THREAT_MODEL](../06-security/THREAT_MODEL.md) when trust boundaries change. | Architecture review |
| Detailed design | OpenAPI for new routes. AsyncAPI and the [realtime catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) for new events. Migrations, indexes and [database schema](../04-backend/DATABASE_SCHEMA.md) updates. Error codes in [ERROR_CATALOG](../03-interfaces/ERROR_CATALOG.md). | Contract review before coding |
| Implementation | Follow `FRONTEND_STANDARDS`, `FLUTTER_STRUCTURE` and the data contract standard. Support vi, en, zh, ja and ko. Update domain documentation in `04-backend` or `05-clients`. | CSS, i18n, mobile policy, lint and unit tests |
| Testing and V&V | Cases in [ACCEPTANCE_CASES](../07-quality/ACCEPTANCE_CASES.md). Entries in [TRACEABILITY_MATRIX](../07-quality/TRACEABILITY_MATRIX.md). Shared Go/TS/Dart envelope fixtures. Before and after measurements for performance changes. | PASS/FAIL/NOT RUN with evidence using the [record template](DOCUMENT_TEMPLATE.md#mẫu-biên-bản) |
| Release | Release notes, feature flags, rollback and monitoring metrics under [RELEASE_MANAGEMENT](../08-operations/RELEASE_MANAGEMENT.md). | Owner decides on merging to `main` and deployment |
| Maintenance and retirement | Plan for retiring old routes and specify support periods for older clients under [MAINTENANCE_AND_RETIREMENT](../08-operations/MAINTENANCE_AND_RETIREMENT.md). | Evidence that all clients migrated and rollback is available |

## 9. Verification and limitations

The document policy gate checks numbered controlled Markdown for required front matter, unique IDs, valid version and date syntax and matching approval-register metadata. It does not establish reviewer authority, validate implementation facts, approve documents or enforce all of this policy. Historical archive contents are outside this automated gate.

## Change history

- 2.0.2 (2026-12-31) — Documented the structural document-policy gate; approval requirements remain unchanged.

- 2.0.1 (2026-12-30) — Translated the policy into English and adopted English for project documentation.

- 2.0.0 (2026-12-30) — Rewrote the policy in Vietnamese. Added the BA prefix, rules against fabricated measurements, a common section structure and section 8 on required documents by stage.
- 1.0.0 (2026-11-19) — Standardized the content and verified the baseline.
