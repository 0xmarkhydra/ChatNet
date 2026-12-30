---
document_id: QA-TDOC-001
title: Test Documentation and Evidence Templates
version: 1.1.0
status: Draft
owner: Quality Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# Test Documentation and Evidence Templates

## Summary

Use a reusable test specification and a separate immutable record for each execution. These templates apply ISO/IEC/IEEE 29119-3 concepts to ChatNet.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [scripts/check-openapi-routes.test.mjs:1](../../scripts/check-openapi-routes.test.mjs#L1).

## 2. Test information items

| Item | Source and owner | Open information |
|---|---|---|
| Policy and plan | [Quality assurance plan](QUALITY_ASSURANCE_PLAN.md), QA lead | Assign the team, calendar, resources and approved exclusions for each cycle. |
| Strategy | [Risk and test levels](TEST_STRATEGY.md), QA lead | Confirm platforms and dependencies for the target. |
| Design and cases | [Acceptance cases](ACCEPTANCE_CASES.md), feature owner | Supply concrete fixtures, boundaries and preconditions. |
| Procedures | Execution owner | Identify ordered checkpoints, recovery and cleanup. |
| Results and anomalies | Test operator | Preserve the original outcome and attach each retest separately. |
| Status and completion | QA and release owner | Decide which risks to carry and who accepts each one. |

## 3. Conventions

Use stable REQ or NFR identifiers. TC identifies a scenario and AC identifies an observable checkpoint. A run ID binds results to a build, environment, operator and timestamp. Link each incident to the failed run and subsequent retest. Store only redacted evidence.

## 4. Relationships

Use the [traceability matrix](TRACEABILITY_MATRIX.md) to select cases. Prepare the environment, execute in order, compare actual and expected state, file anomalies, retest corrections and report remaining risk. Preserve the earlier failing record.

## 5. Templates

### 5.1 Test case specification

| Field | Required content |
|---|---|
| Identity | TC, AC, requirement, domain, owner, revision and risk level |
| Intent | Failure prevented, positive or negative path, verification method |
| Setup | Roles, permissions, synthetic data, starting state, dependencies and configuration |
| Procedure | Ordered actions with observation points, explicit expected output and timing constraints |
| Completion | Final database, API and UI state, cleanup, evidence location and pass rule |

### 5.2 Test procedure

Record the procedure ID, prerequisites, tools and versions, fixture creation, checkpoint order, stop conditions, retry policy, recovery steps, cleanup verification and responsible operator. Identify steps whose repetition could duplicate effects.

### 5.3 Execution record

| Run ID and SHA | UTC start and end | Platform and fixture | AC | Expected | Actual | Status | Evidence and operator |
|---|---|---|---|---|---|---|---|
| Pending | Pending | Pending | Pending | From specification | No run | NOT RUN | Pending |

### 5.4 Incident report

Record incident ID, run ID, requirement, severity, reproducibility, sanitized steps, expected and observed behavior, impact, affected versions, owner and disposition. Record the fix SHA and follow-up run without changing original evidence.

### 5.5 Status report

State the reporting period, tested revisions, executed and outstanding cases by priority and status, blockers, environment gaps, open incidents, schedule impact and owners. Keep skipped checks separate from passing checks.

### 5.6 Completion report

List target, scope, excluded work, final coverage, unresolved risks, deferred tests, release recommendation, acceptance authority, evidence retention and approval date. Mark decisions pending until the responsible person records them.

## 6. Worked example

[AC-AUTH-005](ACCEPTANCE_CASES.md#ac-auth-005) belongs to [TC-AUTH-001](ACCEPTANCE_CASES.md#tc-auth-001) and [REQ-AUTH-005](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-auth-005). Prepare two independent unverified challenges with synthetic accounts. Submit an incorrect OTP to the first and an expired OTP to the second. Inspect both API results and persisted sessions. Neither challenge may issue a session. Record separate sanitized responses and remove fixtures. This example has not been executed.

## 7. Baseline evidence examples

For this commit, cite the [Flutter Web workflow](../../.github/workflows/flutter-web-ci.yml), [Web/PWA workflow](../../.github/workflows/web-pwa-ci.yml), or [travel privacy integration source](../../backend/cmd/feed/travel_privacy_integration_test.go) as the planned procedure. An execution record must include the exact invoked command, SHA, prerequisites and run output, including skipped cases; a workflow file alone is not a run record.

## Verification and limitations

Compare fields with the [V&V plan](VERIFICATION_AND_VALIDATION_PLAN.md). Missing input, execution or evidence must be recorded explicitly. Template examples cannot establish PASS.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Mapped 29119-3 information items and added test record templates and an example.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
