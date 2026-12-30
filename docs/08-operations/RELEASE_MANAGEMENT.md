---
document_id: OPS-REL-001
title: Release Management
version: 1.1.0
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

## Verification and limitations

Review the [desktop evidence](../archive/desktop/10_BATCH_05_STATUS.md) only for its recorded scope. A build does not authorize merge, deployment or store submission. Release actions: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
