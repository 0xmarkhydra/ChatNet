---
document_id: OPS-REL-001
title: Release Management
version: 1.1.1
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Release Management

## Summary

Treat build, verification, approval and publication as distinct release states.

## 1. Scope and audience

Operators, service owners and release engineers. Source reference: [.github/workflows/mobile-policy-ci.yml:32](../../.github/workflows/mobile-policy-ci.yml#L32).

## 2. Decision flow

| State | Evidence required |
|---|---|
| Built | Commit, toolchain, target, artifact identity and digest |
| Verified | [CI results](../07-quality/CI_QUALITY_GATES.md), [acceptance scope](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md), known defects and skipped checks |
| Approved | Owner decision, rollout limits, rollback target and accepted risks |
| Published | Actual target, timestamp, release identifier, health and post-release checks |

For Web/PWA include service worker update and cache compatibility. For desktop distinguish unsigned internal builds from distributed packages. For Flutter verify native signing, store metadata and device acceptance independently. For backend assess database compatibility and client support before rollback.

## 3. Rollback

Stop expansion when agreed error, latency or correctness limits are crossed. Identify the last compatible build. Rehearse database recovery if required. After rollback verify authentication, delivery and critical reads. Preserve evidence from both versions and document the decision.

## 4. Contacts entity-route pilot (AGENT-191)

The current D snapshot exposes legacy and versioned friends/request reads in parallel. The Web adapter selects the new route directly and falls back only on a non-aborted 404. It is not a server-controlled rollout flag. Before activating a pilot, the client owner must implement and verify a session-scoped, default-off selection of legacy versus entity routes; do not enable it by changing authentication, making 401/403 into fallback, or persisting cross-account data. Keep legacy reads and writes compatible.

| Phase | Gate before expansion |
|---|---|
| Isolated fixture | Verify ordered IDs, empty lists, authorization, account switching, late responses, legacy fallback, malformed responses and both read routes; complete AGENT-188/189 evidence. |
| Internal opt-in | Owner approves flag control, release SHA, cohort, measurement window and numerical budgets. Start with internal test accounts only. |
| Limited cohort | Owner approves each increase after comparing route-specific metrics with a matching legacy control; no deployment is implied by acceptance of this plan. |
| General availability | Require contract and client parity, measured budgets, verified rollback and explicit owner approval. |

Stop expansion immediately on any data integrity, session isolation, permission or compatibility regression. Stop when an agreed numerical budget is crossed; until budgets are set and measured, remain at isolated fixtures. Roll back the client cohort to legacy reads with session/query cache invalidation and cancellation of in-flight entity reads; retain legacy endpoints and do not roll back data or replay writes. If a flag is unavailable, roll back to the previously verified compatible client build instead. See the [monitoring and recovery runbook](DEPLOYMENT_AND_OPERATIONS.md#4-contacts-entity-route-monitoring).

## Verification and limitations

Review the [desktop evidence](../archive/desktop/10_BATCH_05_STATUS.md) only for its recorded scope. A build does not authorize merge, deployment or store submission. Release actions: NOT RUN.

## Change history

- 1.1.1 (2026-12-30) — Added the proposed Contacts entity-route staged rollout and rollback gates (AGENT-191); no release authorization.
- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
