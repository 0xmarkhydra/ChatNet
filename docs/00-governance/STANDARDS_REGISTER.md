---
document_id: GOV-STD-001
title: Standards Register and Tailoring Profile
version: 1.1.3
status: Draft
owner: Engineering Governance
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 15289:2019"
---

# Standards Register and Tailoring Profile

## Summary

Use 29148 for requirements, 42010 for architecture descriptions, 12207 and 15289 for lifecycle records, 730 and 1012 for quality and V&V, and 29119 for testing. These entries record selective adoption without claiming certification.

## 1. Purpose

This register identifies the external standards and specifications used to shape ChatNet documentation and engineering practice. The register distinguishes normative standards from supporting technical specifications and security/accessibility guidance.

**Important:** adopting a document structure or checklist does not establish certification, independent conformance, or compliance. A formal assessment would require a defined scope, evidence, competent assessors and recorded findings.

## 2. Primary software and systems engineering standards

| Reference | Current published edition/status | ChatNet application |
|---|---|---|
| ISO/IEC/IEEE 29148:2018 | Active | Requirements engineering, requirement quality, SRS and traceability |
| ISO/IEC/IEEE 42010:2022 | Active | Architecture descriptions, stakeholders, concerns, viewpoints and models |
| ISO/IEC/IEEE 12207:2026 | Active; published 2026-04-15 | Software lifecycle process tailoring across development, maintenance and retirement |
| IEEE 730-2026 | Active; published 2026-08-21 | Software quality assurance planning, controls and evidence |
| IEEE 1012-2024 | Active; published 2025-08-22 | Verification and validation activities and independence appropriate to risk |
| ISO/IEC/IEEE 15289:2019 | Active published edition | Purpose/content of lifecycle information items and documentation |
| ISO/IEC 25010:2023 | Published, Edition 2 | Product quality model used to structure non-functional quality concerns |

### 2.1 Software testing series

| Reference | Edition | Use |
|---|---:|---|
| ISO/IEC/IEEE 29119-1 | 2022 | Testing concepts and vocabulary |
| ISO/IEC/IEEE 29119-2 | 2021 | Test processes |
| ISO/IEC/IEEE 29119-3 | 2021 | Test documentation |
| ISO/IEC/IEEE 29119-4 | 2021 | Test design techniques |

### 2.2 Standards currency note

- IEEE 12207-2026 supersedes the 2017 edition.
- IEEE 730-2026 supersedes IEEE 730-2014.
- IEEE/ISO/IEC 42010-2022 supersedes 42010-2011.
- As checked on 2026-11-19, [ISO/IEC/IEEE 29148:2018](https://www.iso.org/standard/72089.html) remains the published edition. [ISO/IEC/IEEE DIS 29148](https://www.iso.org/standard/94091.html) is a draft replacement and is not the basis of the current SRS.
- [ISO/IEC/IEEE 15289:2019](https://www.iso.org/standard/74909.html) remains the published edition. [ISO/IEC/IEEE DIS 15289](https://www.iso.org/standard/94699.html) is a draft replacement and does not supersede the published edition. Recheck the issuing bodies before changing either reference.
- ISO/IEC/IEEE 29119-1 is edition 2022; Parts 2, 3 and 4 are edition 2021. Do not label the entire series as 2021.

## 3. Supporting interface, security and accessibility specifications

| Reference | Status / edition | ChatNet application |
|---|---|---|
| OpenAPI Specification 3.2.1 | Published specification | HTTP description. See the [specification](../03-interfaces/openapi.json) and [API catalog](../03-interfaces/API_CATALOG.md) for coverage. New routes MUST have complete OpenAPI definitions under [CONTRACT_GOVERNANCE](../03-interfaces/CONTRACT_GOVERNANCE.md). |
| AsyncAPI Specification 3.1.0 | Published specification | The [limited contract](../03-interfaces/realtime.asyncapi.json) describes only two SSE event payloads. |
| IETF RFC 9110 | Internet Standard | HTTP semantics, methods, status codes and idempotency considerations |
| IETF RFC 9420 | Proposed Standard | Messaging Layer Security (MLS) protocol reference for the E2EE pilot |
| IETF RFC 9846 | Proposed Standard, July 2026 | Current TLS 1.3 specification; supersedes RFC 8446 |
| OWASP ASVS 5.0.0 | Stable release, 2025-05-30 | Web/API security verification requirements and control review |
| W3C WCAG 2.2 | W3C Recommendation, 2024-12-12 | Accessibility requirements for Web/PWA interfaces |

These references supplement, but do not replace, the primary lifecycle, requirements, architecture, quality and V&V standards.

## 4. Tailoring for ChatNet

| Discipline | Required application |
|---|---|
| Product and requirements | Maintain a testable SRS, stable requirement IDs, source authority and acceptance criteria |
| Architecture | Maintain context, container/service, deployment and data viewpoints; record decisions as ADRs |
| Interfaces | Maintain a source-derived route catalog now; create a validated OpenAPI description only after request/response schemas are verified |
| Security | Maintain threat boundaries, trust assumptions, abuse cases, access controls and residual risks |
| Testing | Link requirements to test conditions, test cases, executions and evidence; never infer PASS from source presence |
| Operations | Maintain reproducible local setup, environment contract, deployment topology, release controls and recovery procedures |
| Accessibility | Use WCAG 2.2 as the target reference; record tested criteria and known gaps instead of claiming blanket conformance |

## 5. Official references

1. [ISO/IEC/IEEE 29148:2018 — Requirements engineering](https://standards.ieee.org/ieee/29148/6937/)
2. [ISO/IEC/IEEE 42010-2022 — Architecture description](https://standards.ieee.org/ieee/42010/6846/)
3. [ISO/IEC/IEEE 12207-2026 — Software life cycle processes](https://standards.ieee.org/ieee/12207/11416/)
4. [IEEE 730-2026 — Software quality assurance processes](https://standards.ieee.org/ieee/730/10854/)
5. [IEEE 1012-2024 — Verification and validation](https://standards.ieee.org/ieee/1012/7324/)
6. [ISO/IEC/IEEE 15289-2019 — Lifecycle information items](https://standards.ieee.org/ieee/15289/7196/)
7. [ISO/IEC 25010:2023 — Product quality model](https://www.iso.org/standard/78176.html)
8. [ISO/IEC/IEEE 29119-1:2022](https://www.iso.org/standard/81291.html), [29119-2:2021](https://www.iso.org/standard/79428.html), [29119-3:2021](https://www.iso.org/standard/79429.html), [29119-4:2021](https://www.iso.org/standard/79430.html)
9. [OpenAPI Specification](https://spec.openapis.org/oas/v3.2.1.html)
10. [RFC 9110 — HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html), [RFC 9420 — MLS](https://www.rfc-editor.org/rfc/rfc9420.html), [RFC 9846 — TLS 1.3](https://www.rfc-editor.org/rfc/rfc9846.html)
11. [OWASP ASVS 5.0.0](https://asvs.owasp.org/)
12. [WCAG 2.2](https://www.w3.org/TR/wcag/)

13. [AsyncAPI 3.1.0](https://www.asyncapi.com/blog/release-notes-3.1.0) — reference for the [limited SSE event contract](../03-interfaces/realtime.asyncapi.json).

## 6. Review cadence

The owner SHOULD review this register at least once per major documentation revision and whenever a referenced standard is superseded, withdrawn or materially revised. Standards status is checked against the issuing organization, not inferred from third-party summaries.

## 7. Publisher verification record

Checked publisher pages on 2026-11-19. Results reflect those pages unless a third-party summary is explicitly identified.

| Reference | Publisher statement | Comparison with sections 2 and 3 |
|---|---|---|
| IEEE/ISO/IEC 12207-2026 | Active, published 2026-04-15, replaces IEEE 12207-2017 | Matches |
| IEEE 730-2026 | Active, published 2026-08-21, replaces IEEE 730-2014 | Matches |
| IEEE 1012-2024 | Active, published 2025-08-22, replaces 1012-2016 | Matches |
| IEEE/ISO/IEC 42010-2022 | Active, published 2022-11-07, replaces 42010-2011 | Matches |
| IEEE/ISO/IEC 29148-2018 | Active, published 2018-11-30. The page lists revision project P29148 as a Draft International Standard pending publication | Matches |
| IEEE/ISO/IEC 15289-2019 | Active, published 2019-07-19. Project P15289 remains in draft | Matches |
| RFC 9846 | Proposed Standard, July 2026, obsoletes RFC 8446 | Matches |
| RFC 9420 | Proposed Standard, July 2023 | Matches |
| OpenAPI Specification 3.2.1 | Listed at spec.openapis.org on 10 September 2026 | Matches |
| AsyncAPI 3.1.0 | Release notes dated 2026-01-31 | Matches |
| OWASP ASVS 5.0.0 | Stable release, 2025-05-30 | Matches |
| W3C WCAG 2.2 | Recommendation, 2024-12-12. The page includes errata | Matches |
| ISO/IEC 25010:2023 | Page `committee.iso.org`: Edition 2, Published (stage 60.60), published 2023-11-15, replaces withdrawn 25010:2011. The IEC webstore also lists 2023-11-15 | Matches |
| ISO/IEC/IEEE 29119-1:2022 | Page `committee.iso.org`: Edition 2, Published, stage 60.60 on 2022-02-04, replaces the withdrawn 2013 edition | Matches |
| ISO/IEC/IEEE 29119-2:2021 | Page `committee.iso.org`: Edition 2, Published, 2021-10-28 | Matches |
| ISO/IEC/IEEE 29119-3:2021 | Page `committee.iso.org`: Edition 2, Published, 2021-10-28, replaces the withdrawn 2013 edition | Matches |
| ISO/IEC/IEEE 29119-4:2021 | Page `committee.iso.org`: Edition 2, Published, 2021-10-28, replaces the withdrawn 2015 edition | Matches |

Automated access to `www.iso.org` returned HTTP 403. Reviewers consulted ISO’s own `committee.iso.org` pages for the same standard numbers. The project excludes 29119-5:2024 and TR 29119-6.

## Change history

- 1.1.3 (2026-12-30) — Translated the document into English.

- 1.1.2 (2026-12-30) — Removed the copied API operation count to prevent drift. Referenced CONTRACT_GOVERNANCE.

- 1.1.1 (2026-11-19) — Updated section 7 to identify ISO pages as sources for ISO entries.
- 1.1.0 (2026-11-19) — Added section 7 to record checks of identifiers and dates against publisher pages.
- 1.0.0 (2026-11-19) — Standardized the content and verified the baseline.
