---
document_id: GOV-BASE-001
title: Documentation Baseline and Change Control
version: 2.0.1
status: Draft
owner: Engineering Governance
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 15289:2019"
---

# Documentation Baseline and Change Control

## Summary

The documentation describes a fixed source commit. It excludes uncommitted changes from other checkouts. The current baseline is `a868c2c7`, combining `sub-main@5e23db61` with six branches merged on 2026-12-30. Recheck routes, migrations, IPC, CI and release status when the baseline changes.

## 1. Scope and audience

This policy defines the baseline, source precedence and procedures for changing the baseline. It applies to authors and reviewers.

## 2. Current baseline

| Field | Value |
|---|---|
| Source branch | `sub-main` |
| Commit | `a868c2c7182a1fbb1321e57047820b256cd67005`. Base `sub-main@5e23db61` (merge of PR #632) plus merges of `docs/api-data-standard` (PR #633), `fix/plane-agent-168`, `fix/plane-agent-170-seller`, `fix/plane-agent-172`, `fix/web-proxy-dns` and `fix/auth-test-cleanup`. |
| Documentation branch | `docs/entity-data-architecture-report` |
| Current scope | Rewrite the documentation using the ISO/IEC/IEEE framework and incorporate the Has/Object/State/Sync data standard. |
| Unmerged branches | `origin/refactor/solid` (mobile and backend conflicts), `origin/docs/sovo-threads-feed-travel-badges-design` (conflict in `docs/design/ChatNet-Mobile.figcraft`). Awaiting the owner’s decision. |
| Integration | The user authorizes commits and pushes to `sub-main` only and excludes `main`. |

### 2.1 Older baselines still in use

Documents retaining earlier baselines on 2026-12-30 and the reasons for retention

| Document | Baseline | Reason for deferred verification |
|---|---|---|
| [USE_CASES](../01-product/USE_CASES.md) | `40c1f1b` | Product needs to reconfirm workflows after 2,109 commits. Time did not permit a step-by-step review. [Domain business analysis](../01-product/DOMAIN_BUSINESS_ANALYSIS.md) provides a more recent data review. |

Outside this table, documents assigned to Ufo (03 except two files, 04–08) record individual baselines in their front matter.

Documents awaiting review retain `40c1f1b` (2026-11-19) or `16071abb` (2026-12-15) in their front matter. Each document must identify the baseline it actually covers. Do not assume earlier findings apply to `5e23db61`.

## 3. Source precedence

1. Code and tests at the baseline.
2. Owner decisions recorded in the [approval register](APPROVAL_REGISTER.md) or approved ADRs.
3. Documentation verified against the baseline.
4. Legacy documents, handoffs and proposals.

Record uncommitted changes only as observations. They MUST NOT appear as baseline facts. Production readiness requires evidence from the relevant environment. A local checkout alone cannot establish it.

## 4. Scope boundaries

This effort covers only `README.md`, Markdown and interface specifications under `docs/`, indexes and Mermaid diagrams. Authors MUST NOT modify application code, tests, package manifests, migrations, Dockerfiles, workflows, environment files, secrets or runtime configuration. Documentation alone implies no staging, commit, push, merge, deployment or production action.

<a id="5-nhật-ký-thay-đổi-baseline"></a>

## 5. Baseline change log

| Date | Change | Baseline / evidence |
|---|---|---|
| 2026-11-19 | Began ISO/IEC/IEEE documentation standardization | `40c1f1b`, branch `docs/ieee-standardization` |
| 2026-11-19 | Recorded Feed differences without changing the baseline | Git diff from `40c1f1b` to `3664430` |
| 2026-12-15 | Partially rechecked architecture, security and interfaces | `16071abb` |
| 2026-12-30 | Unified documentation and added ADR-0007 through ADR-0009 and the data contract standard | Checked at `5e23db61` |
| 2026-12-30 | Merged six branches at the user’s request and changed the baseline | `a868c2c7`. Rechecked cited source files affected by the merges. |

## 6. Changing the baseline

When integrating source changes, update the baseline commit and recheck the following items.

- Service routes and authorization middleware. Run `node docs/03-interfaces/verify-inventory.cjs`.
- Database schema and migration order.
- Frontend feature boundaries and API clients.
- Desktop IPC and native security controls.
- Flutter source and build status.
- CI workflows and test scripts.
- Feature status and residual security risks.

Documents awaiting verification against the new baseline MUST retain their previous baseline in the front matter.

## 7. Verification and limitations

Search `docs/` for `baseline_commit:` to list active baselines. Verify `5e23db61` with `git log -1 5e23db61`.

## Change history

- 2.0.1 (2026-12-30) — Translated the document into English.

- 2.0.0 (2026-12-30) — Rewrote the document in Vietnamese. Changed the baseline to `5e23db61` and added source precedence and the baseline change log.
- 1.0.0 (2026-11-19) — Standardized the content and verified the baseline.
