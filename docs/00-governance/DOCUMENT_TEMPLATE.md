---
document_id: GOV-TPL-001
title: Document and Verification Record Templates
version: 1.0.2
status: Draft
owner: Engineering Governance
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 15289:2019, ISO/IEC/IEEE 29119-3:2021"
---

# Document and Verification Record Templates

## Document template

```markdown
---
document_id: AREA-PURPOSE-001
title: Title
version: 1.0.0
status: Draft
owner: Accountable role
baseline_commit: Source commit SHA
last_updated: YYYY-MM-DD
normative_basis: "Standards references"
---

# Title

## Scope and audience

## Content and supporting sources

## Verification and limitations

## Change history
```

For new requirements, include the ID, observable criteria, priority and case ID. For ADRs, include context, alternatives, decision, consequences and review. For operations, specify the trigger, recovery checks and responsible party. See [Document control](DOCUMENT_CONTROL.md) for status definitions.

<a id="mẫu-biên-bản"></a>

## Verification record template

| Field | Record during verification |
|---|---|
| Scope | Documentation, code, integration, device or release |
| Case and requirement IDs | TC-ID, REQ-ID or NFR-ID |
| Version under review | SHA, build ID, artifact type |
| Environment | Date and time, OS/browser, test data, provider/fixture |
| Procedure and results | Command or steps, expected result, actual result |
| Evidence | Link to sanitized logs/traces or suitable screenshots, reviewer |
| Status | PASS / FAIL / NOT RUN / BLOCKED and open risks |

## Change history

- 1.0.2 (2026-12-30) — Translated the document into English.

- 1.0.1 (2026-12-30) — Updated the baseline. Aligned the section structure with DOCUMENT_CONTROL 2.0.0.
- 1.0.0 (2026-11-19) — Standard template for records and evidence.
