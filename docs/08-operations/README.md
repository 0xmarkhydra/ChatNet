---
document_id: OPS-INDEX-001
title: Operations and Release Guide
version: 1.2.0
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Operations and Release Guide

## Summary

Select the procedure for the deployment target and change type.

## 1. Scope and audience

Operators, service owners and release engineers. Source reference: [docker-compose.yml:1](../../docker-compose.yml#L1).

## 2. Procedures

1. [Prepare local development](LOCAL_DEVELOPMENT.md).
2. [Identify configuration sources](ENVIRONMENT_CONFIGURATION.md).
3. [Deploy and diagnose failures](DEPLOYMENT_AND_OPERATIONS.md).
4. [Review release and rollback decisions](RELEASE_MANAGEMENT.md).
5. [Plan recovery, maintenance and retirement](MAINTENANCE_AND_RETIREMENT.md).

## Verification and limitations

Confirm the environment, operator, release revision and recovery evidence. Repository configuration alone cannot establish live state.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.1.0 (2026-11-19) — Linked maintenance, recovery and retirement procedures.
- 1.0.0 (2026-11-19) — Initial baseline draft.
