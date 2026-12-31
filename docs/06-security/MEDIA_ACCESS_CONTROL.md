---
document_id: SEC-MEDIA-001
title: Media Access Control
version: 1.1.0
status: Draft
owner: Security and Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Media Access Control

## Summary

A conversation lock can limit media delivery. Private responses require separate controls from public assets.

## 1. Scope and audience

Service owners, security reviewers and client developers. Source reference: [backend/cmd/chat/media_access.go:148](../../backend/cmd/chat/media_access.go#L148).

## 1.1.Security objective

Media access must be scoped to an authorized user and conversation at the time of access. A database reference or opaque media ID is not an authorization capability.

## 2. Current source behavior

The Chat service supports presigned upload, upload relay and media retrieval. A server-signed media ticket is bound to media ID, viewer ID and expiry and has a one-hour lifetime. The serving handler verifies the signature and rechecks access before serving the object.

The upload relay token is separately bound to user, object reference, byte count, content type and expiry. The handler bounds the body to the authorized byte count.

## 3. Revocation model

New media requests should be denied when current access policy no longer permits the viewer, including membership removal, block or recall where the handler's policy applies.

Revocation is bounded:
- a ticket can remain usable until expiry, subject to server-side revalidation;
- a direct provider presigned URL may remain valid until its own expiry;
- bytes already downloaded cannot be revoked;
- an in-progress transfer may not be terminated instantly;
- backups, object versions, replicas and caches require separate deletion evidence.

## 4. Required controls

- Private object bucket and no public ACL.
- Short-lived, narrowly scoped upload/download capabilities.
- Server-side ownership, membership, block and visibility checks.
- Content-type and byte-size validation.
- No signed URL query string in access logs.
- No-store/private cache policy for sensitive media responses.
- Key and signing-secret rotation plan.
- Auditable orphan cleanup and object deletion.

## 5. Test matrix

| Case | Expected result |
|---|---|
| Valid ticket, authorized viewer | Media served |
| Expired ticket | Rejected |
| Tampered signature | Rejected |
| Ticket copied to another viewer | Rejected |
| Membership removed before new request | Rejected |
| User blocked before new request | Rejected where policy applies |
| Media recalled/deleted | New request rejected |
| Upload exceeds authorized bytes | Rejected without unbounded body read |
| Wrong content type or object reference | Rejected |
| Object missing from storage | Safe unavailable response; no data leak |

## 6. Deletion and recovery caution

The distributed-media proposal does not authorize deleting production S3/R2 objects. Object deletion requires a separately approved retention policy, recovery evidence, audit record and owner decision. Do not infer physical deletion from removal of a database row.

## Baseline evidence and delivery paths

Read [media authorization](../../backend/cmd/chat/media_access.go), the [bounded upload relay](../../backend/cmd/chat/media_upload_relay.go) and [authorization integration tests](../../backend/cmd/chat/media_access_integration_test.go) together. Direct object-store upload and backend relay are alternative delivery paths; switching paths is not a change to viewer read authorization. Deployment verification must distinguish fresh application-authorized reads from transfer already in progress and object-store URLs already issued.

## Verification and limitations

Test two accounts before and after revocation. Distinguish new requests from issued URLs and copies already downloaded. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence with source at commit 16071abb.
