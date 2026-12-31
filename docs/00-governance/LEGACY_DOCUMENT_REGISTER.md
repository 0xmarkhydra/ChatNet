---
document_id: GOV-LEG-001
title: Legacy Document Register
version: 1.1.5
status: Draft
owner: Documentation Workstream
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 15289:2019"
---

# Legacy Document Register

## Summary

The project retains older documents to trace decisions and results by iteration. The tables distinguish active engineering guidance, proposals and superseded documents.

## 1. Purpose

This register maps archives, proposals and engineering guidance to documents applicable at the baseline. Handoffs and test reports retain their original content and baselines. Internal links use current directories.

Use **Classification** to distinguish historical records, proposals and active guidance. **Read next** points to the current baseline description. For active guidance, these links provide context while the original rules remain in force.

## 2. Product, security and feature specifications

| Original file | Classification | Read next |
|---|---|---|
| [BLOCK_USER_CROSS_SERVICE_POLICY.md](../archive/features/BLOCK_USER_CROSS_SERVICE_POLICY.md) | Historical policy and acceptance matrix; retain as source evidence | [Identity, privacy and blocking](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md) |
| [CALL_LIVE_TRANSLATION_WEB.md](../archive/features/CALL_LIVE_TRANSLATION_WEB.md) | Historical design note; current state re-baselined | [Calls and translation](../04-backend/CALLS_AND_TRANSLATION.md), [AI/call privacy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md) |
| [CALL_UI_UX_V2_WEB.md](../archive/features/CALL_UI_UX_V2_WEB.md) | Historical UI specification | [Web/PWA](../05-clients/WEB_PWA.md), [Design/accessibility](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md) |
| [CHATNET_AI_MARKETPLACE_SPEC.md](../proposals/CHATNET_AI_MARKETPLACE_SPEC.md) | Product proposal; AI seller workflow remains proposed | [Marketplace](../04-backend/MARKETPLACE.md), [Feature status](../01-product/FEATURE_STATUS_REGISTER.md) |
| [CHATNET_POINT_COIN_PRODUCT_SPEC.md](../proposals/CHATNET_POINT_COIN_PRODUCT_SPEC.md) | Product specification, not implementation evidence | [Point/Coin product status](../04-backend/POINT_COIN_PRODUCT_SPEC.md) |
| [CONVERSATION_CATEGORIES.md](../archive/features/CONVERSATION_CATEGORIES.md) | Feature-specific behavior reference | [Chat and groups](../04-backend/CHAT_AND_GROUPS.md) |
| [E2EE_IMPLEMENTATION_MASTER_PLAN.md](../archive/features/E2EE_IMPLEMENTATION_MASTER_PLAN.md) | Historical implementation plan and pilot evidence; retain detailed history | [E2EE/MLS status](../06-security/E2EE_MLS_STATUS.md) |
| [MEDIA_ACCESS_REVOCATION.md](../archive/features/MEDIA_ACCESS_REVOCATION.md) | Historical access-revocation specification | [Media access control](../06-security/MEDIA_ACCESS_CONTROL.md) |
| [PROFILE_NOTES.md](../archive/features/PROFILE_NOTES.md) | Feature-specific API note | [Identity and contacts](../04-backend/IDENTITY_AND_CONTACTS.md) |
| [SOCO_UI_IMPLEMENTATION.md](../archive/features/SOCO_UI_IMPLEMENTATION.md) | Historical UI implementation and QA notes | [Design/accessibility](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md) |

## 3. Platform and engineering documents

| Original file | Classification | Read next |
|---|---|---|
| [ENTITY_DATA_BA.md](../archive/engineering/ENTITY_DATA_BA.md), [DATA_STANDARDS.md](../archive/engineering/DATA_STANDARDS.md) (merged from PR #633) | Superseded. The envelope and routing conventions conflict. `AGENTS.md` now points to the successor (2026-12-30). | [Data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md), [ADR-0007](../09-decisions/0007-normalized-entity-contract.md), [Domain business analysis](../01-product/DOMAIN_BUSINESS_ANALYSIS.md) |
| [ENTITY_DATA_ARCHITECTURE_REVIEW.md](../archive/engineering/ENTITY_DATA_ARCHITECTURE_REVIEW.md), [ARCHITECTURE_AND_DOCS_UPGRADE_PROPOSAL.md](../archive/engineering/ARCHITECTURE_AND_DOCS_UPGRADE_PROPOSAL.md) | Review records dated 2026-12-30, retained as evidence | [ADR-0007](../09-decisions/0007-normalized-entity-contract.md) through [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md) |
| [FRONTEND_STRUCTURE.md](../engineering/FRONTEND_STRUCTURE.md) | Detailed navigation map referenced by AGENTS.md. Verify specific paths against the source tree. | [Frontend architecture](../05-clients/FRONTEND_ARCHITECTURE.md) |
| [AI_SKILLS_SETUP.md](../engineering/AI_SKILLS_SETUP.md) | Retain as tool-specific setup guidance | [Agent workflow](AGENT_WORKFLOW.md) |
| [engineering/FRONTEND_STANDARDS.md](../engineering/FRONTEND_STANDARDS.md) | Active project guidance; remains applicable | [Frontend architecture](../05-clients/FRONTEND_ARCHITECTURE.md) |
| [Frontend mutation stage reports and audits](../archive/engineering/) | Historical 2026-12-03/04/20 evidence; the stable retry, cache, reconciliation and journal rules are consolidated into active guidance. Dated implementation claims are not current release evidence. | [Frontend standards](../engineering/FRONTEND_STANDARDS.md), [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md), [Marketplace](../04-backend/MARKETPLACE.md) |
| [engineering/UI_FOUNDATION.md](../engineering/UI_FOUNDATION.md) | Active UI implementation guidance; remains applicable | [Design/accessibility](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md) |
| [engineering/AGENT_FILE_OWNERSHIP.md](../engineering/AGENT_FILE_OWNERSHIP.md) | Active concurrency and file ownership policy | [Agent workflow](AGENT_WORKFLOW.md) |
| [engineering/UI_SKILL_ORCHESTRATION.md](../engineering/UI_SKILL_ORCHESTRATION.md) | Active UI skill dispatch policy | [Agent workflow](AGENT_WORKFLOW.md) |

### Flutter conversion reports

[Chat/PWA](../archive/flutter/flutter-chat-pwa-parity.md), [Contacts](../archive/flutter/flutter-contacts-pwa-parity.md), [step 2](../archive/flutter/flutter-migration-step2.md), [step 3](../archive/flutter/flutter-migration-step3.md) and [step 4](../archive/flutter/flutter-migration-step4.md) document individual iterations. Consult [Flutter client](../05-clients/MOBILE_FLUTTER.md) before using them to assess the current baseline.

## 4. Desktop documents

| Original file | Classification | Read next |
|---|---|---|
| [desktop/README.md](../archive/desktop/README.md) | Historical index; current desktop state is documented separately | [Electron desktop](../05-clients/DESKTOP_ELECTRON.md) |
| [desktop/01_PRODUCT_SCOPE.md](../archive/desktop/01_PRODUCT_SCOPE.md) | Historical PRD; contains planned-state wording that predates implementation | [Electron desktop](../05-clients/DESKTOP_ELECTRON.md), [Feature status](../01-product/FEATURE_STATUS_REGISTER.md) |
| [desktop/02_TECH_ARCHITECTURE.md](../archive/desktop/02_TECH_ARCHITECTURE.md) | Historical architecture proposal; reconcile against current Main/Preload source | [Electron desktop](../05-clients/DESKTOP_ELECTRON.md) |
| [desktop/03_IMPLEMENTATION_BACKLOG.md](../archive/desktop/03_IMPLEMENTATION_BACKLOG.md) | Historical task and batch record | [Quality plan](../07-quality/QUALITY_ASSURANCE_PLAN.md), [Release management](../08-operations/RELEASE_MANAGEMENT.md) |
| [desktop/04_QA_RELEASE_GATES.md](../archive/desktop/04_QA_RELEASE_GATES.md) | Historical gate definition; current commands are in package/workflow source | [CI gates](../07-quality/CI_QUALITY_GATES.md), [Release management](../08-operations/RELEASE_MANAGEMENT.md) |
| [desktop/05_AGENT_HANDOFF.md](../archive/desktop/05_AGENT_HANDOFF.md) | Historical handoff; retain unchanged | [Agent workflow](AGENT_WORKFLOW.md) |
| [B01](../archive/desktop/06_BATCH_01_STATUS.md) · [B02](../archive/desktop/07_BATCH_02_STATUS.md) · [B03](../archive/desktop/08_BATCH_03_STATUS.md) · [B04](../archive/desktop/09_BATCH_04_STATUS.md) · [B05](../archive/desktop/10_BATCH_05_STATUS.md) | Immutable historical evidence snapshots; statuses are not current without re-verification | [Electron desktop](../05-clients/DESKTOP_ELECTRON.md), [CI gates](../07-quality/CI_QUALITY_GATES.md) |
| [desktop/adr/0001-electron-vs-tauri.md](../archive/desktop/adr/0001-electron-vs-tauri.md) | Existing decision record; retain and reference | [Architecture decisions](../09-decisions/README.md) |

## 5. Historical handoffs

The following are retained without rewriting their dated execution results:
- [Agent 1](../archive/agent-handoffs/CHATNET_AGENT1_HANDOFF.md) and [Agent 2](../archive/agent-handoffs/CHATNET_AGENT2_HANDOFF.md).
- [Agent 3 records](../archive/agent-handoffs/agent-3/), [Agent 4](../archive/agent-handoffs/agent-4/) and [Agent 5](../archive/agent-handoffs/agent-5/).

They are historical evidence only. Any PASS, IN_REVIEW, BLOCKED or NOT RUN result applies to the build, branch, environment and date stated inside the handoff.

## 6. Distributed Media proposal

The [Distributed Media records](../proposals/distributed-media-storage/README.md) include the [specification](../proposals/distributed-media-storage/CHATNET_DISTRIBUTED_MEDIA_RECOVERY_SPEC.md), [BA handoff](../proposals/distributed-media-storage/CHATNET_DISTRIBUTED_MEDIA_RECOVERY_BA_HANDOFF.md) and [QA matrix](../proposals/distributed-media-storage/CHATNET_DISTRIBUTED_MEDIA_RECOVERY_QA_MATRIX.md). The proposal remains unimplemented. Durability is unverified. It authorizes neither actual charges nor deletion of production S3/R2 data.

These files existed at checkout `3664430`. The records and handoff ZIP moved together to `docs/proposals/distributed-media-storage/`.

## 7. Archive lookup

- [MVP README](../archive/README_MVP.md) — baseline snapshot. The root README now serves as the documentation portal.
- [Historical index](../archive/README.md) — handoffs, batch reports and feature notes grouped under `docs/archive/`.

## 8. Retained evidence

Each entry below is a **retained evidence record, original content and baseline kept**. These records describe specific runs or comparisons. Under [Document Control, section 2.1](DOCUMENT_CONTROL.md#21-exceptions), they retain their original format without controlled-document front matter. Assigning the current source SHA would imply that the checks ran again.

| Record | Reason for retention |
|---|---|
| [API contract verification history](../archive/quality/API_CONTRACT_VERIFICATION_HISTORY.md) | Dated schema, route, gateway and event verification evidence from API-GOV-001 v1.3.1; current rules remain in [contract governance](../03-interfaces/CONTRACT_GOVERNANCE.md). |
| [SOCCO_247_BASELINE_20261220](../archive/security/SOCCO_247_BASELINE_20261220.md) | Security scan scope and results on the recorded checkout. |
| [SOCCO_129_DESKTOP_SMOKE_20261220](../archive/quality/SOCCO_129_DESKTOP_SMOKE_20261220.md) | Desktop package checks for the recorded build and environment. |
| [SOCCO_130_WEB_LAYOUT_BASELINE_20261220](../archive/quality/SOCCO_130_WEB_LAYOUT_BASELINE_20261220.md) | Web layout reference for the recorded viewport checks. |
| [SOCCO_144_WEB_CI_8FD4C409](../archive/quality/SOCCO_144_WEB_CI_8FD4C409.md) | Web and Tailwind CI evidence tied to commit `8fd4c409`. |
| [SOCCO_229_GO_CHARACTERIZATION_20261220](../archive/quality/SOCCO_229_GO_CHARACTERIZATION_20261220.md) | Go characterization results tied to the compared revisions. |
| [SOCCO_243_REGRESSION_20261220](../archive/quality/SOCCO_243_REGRESSION_20261220.md) | Integration regression results for the recorded run on 2026-12-20. |
| [SOCCO_243_REGRESSION_8FD4C409](../archive/quality/SOCCO_243_REGRESSION_8FD4C409.md) | Separate regression results tied to commit `8fd4c409`. |

The [historical documentation audit](../archive/quality/DOCS_BASELINE_AUDIT.md#summary) retains `16071abb` because it compares that revision with `40c1f1b`. Changing the baseline would misattribute its route counts to the merged code. Use the [API catalog](../03-interfaces/API_CATALOG.md) for the current inventory.

## Change history

- 1.1.5 (2026-12-31) — Registered archived API contract verification history; retained original evidence checkpoints.

- 1.1.4 (2026-12-31) — Registered historical mutation reviews and the active rule successor; retained document approval and baseline.

- 1.1.3 (2026-12-30) — AGENTS.md now points to DATA_CONTRACT_STANDARD instead of the superseded DATA_STANDARDS.
- 1.1.2 (2026-12-30) — Registered seven historical evidence records and documented the audit baseline exception.

- 1.1.1 (2026-12-30) — Translated the document into English.

- 1.1.0 (2026-12-30) — Recorded the superseded data standards from PR #633, both architecture reviews and their successors.

- 1.0.1 (2026-11-19) — Distinguished active guidance from historical records. Added direct links and cross-checked Flutter reports.

- 1.0.0 (2026-11-19) — Standardized the content and verified the baseline.
