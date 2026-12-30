---
document_id: OPS-MAINT-001
title: Maintenance, Recovery and Retirement
version: 1.1.0
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Maintenance, Recovery and Retirement

## Summary

Service owners track user impact, data recovery, supported clients and end-of-life decisions.

## 1. Scope and audience

Operators, service owners and release engineers. Source reference: [backend/internal/database/migrate.go:366](../../backend/internal/database/migrate.go#L366).

## 2. Monitoring and operations

Monitor health, failed requests, latency, database saturation, Redis availability, SSE reconnects, uploads and provider errors. Link observations to a release and environment. Redact credentials, signed URLs and message content. Capture user reports separately from telemetry.

## 3. Incident response

| Severity | Trigger | Minimum action |
|---|---|---|
| Sev-1 | Private data exposure, lost data or widespread failure of core flows | Contain, notify responsible owners, preserve sanitized evidence and pause rollout. |
| Sev-2 | Degraded feature with a workaround | Isolate using the [runbook](DEPLOYMENT_AND_OPERATIONS.md#runbook), communicate impact and track recovery. |
| Sev-3 | Minor issue outside critical flows | Record an owner and follow-up. |

Document detection, impact, timeline, actions, recovery checks and prevention. Escalation channels and response targets remain open.

## 4. Backup and recovery

Define retention, RPO and RTO for PostgreSQL. Specify Redis persistence separately. Preserve media versions, object metadata and controlled configuration backups. Restore to an isolated target, verify counts, relationships, access rules and file availability, then record elapsed time and maximum observed loss. Obtain approval before switching traffic.

## 5. Maintenance

Review affected requirements and rerun level 3–4 checks for feature changes. Test [migrations](../04-backend/DATABASE_MIGRATIONS.md) on a representative copy. For runtime upgrades review security notices and [CI results](../07-quality/CI_QUALITY_GATES.md). Record remediation dates for security patches. For configuration changes capture owner, injection point and validation without secret values. Update the [standards register](../00-governance/STANDARDS_REGISTER.md) when references change.

## 6. Retirement

Inventory clients and consumers. Announce the support window and migration path. Confirm data export, retention and deletion obligations. Monitor remaining usage, rehearse recovery, then obtain owner approval before disabling a route. Retire credentials and scheduled jobs after confirming no supported dependencies remain. Record final data disposition.

<a name="7-nội-dung-chưa-có-và-quyết-định-mở"></a>
## 7. Open decisions

| ID | Decision | Proposed owner |
|---|---|---|
| OPS-OPEN-01 | Recovery objectives, backup schedule and retention | Platform Engineering and Product |
| OPS-OPEN-02 | On-call ownership, notification channels and response targets | Platform Engineering |
| OPS-OPEN-03 | Upgrade schedule and security patch deadlines | Engineering and Security |
| OPS-OPEN-04 | Monitoring and alerting system | Platform Engineering |
| OPS-OPEN-05 | Export, retention and deletion at retirement | Product and Security |

## Verification and limitations

Require a recovery record and evidence of client migration before retirement. Restore and cutover tests: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Introduced incident management, backup, recovery, maintenance and retirement procedures.
