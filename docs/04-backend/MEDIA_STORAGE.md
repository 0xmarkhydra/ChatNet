---
document_id: BE-MEDIA-001
title: Media Storage and Delivery
version: 1.2.0
status: Draft
owner: Backend and Security Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Media Storage and Delivery

## Summary

Media metadata belongs to the parent resource. Access depends on the current viewer.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/chat/media_access.go:123](../../backend/cmd/chat/media_access.go#L123).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| File | Upstream ETag if present | Parent references | Local upload progress | Byte ranges |

### Proposed changes

Separate durable metadata from temporary URLs. Invalidate cached projections on revocation. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Current storage path

The current source includes an S3-compatible object-store adapter, media presign and relay handlers, media metadata on messages/posts and an authenticated media-serving path.

The Chat service exposes POST /api/media/presign, PUT /api/media/relay and GET /api/media/chat/{id}. The Gateway also exposes a clipboard-image helper. The [Nginx location](../../frontend-nginx.conf.template) for that route disables access logging to avoid recording temporary signed URL parameters. This is a proxy configuration fact, not a guarantee for other hops or routes.

## 2. Media access tickets

The current Chat media ticket:
- is bound to media ID, viewer ID and expiry;
- is signed using a server-side HMAC key;
- has a one-hour lifetime;
- is verified by the media-serving handler;
- rechecks current access and returns forbidden/unavailable when access has been revoked or the media is unavailable.

The one-hour media ticket is not equivalent to an indefinitely public object URL.

## 3. Upload relay capability

The upload relay token is bound to user ID, object reference, byte count, content type and expiry. The verifier rejects expired tokens and tokens with expiry beyond its configured upper window. The relay handler uses a bounded request body reader based on the authorized byte count.

The relay token is distinct from a viewer media ticket and from a provider-generated presigned URL.

## 4. Orphan cleanup

The Chat service defines a seven-day orphan retention period and runs cleanup on a 12-hour ticker. Cleanup jobs use a bounded execution context. This describes the source behavior; production object lifecycle and deletion audit must still be verified in the actual storage environment.

## 5. Revocation limitations

- New media requests can be denied when current access policy no longer permits the viewer.
- An already issued media ticket remains valid only within its expiry and subject to handler revalidation.
- A provider presigned URL issued directly to a client may remain valid until its own expiry; the application cannot claw back bytes already downloaded.
- A transfer already in progress may not be instantaneously terminated by a later membership or block change.
- Deleting a database reference does not by itself prove that all object versions, replicas, backups and caches have been purged.

## 6. Security requirements

- Keep buckets private and use scoped capabilities.
- Validate object ownership, MIME/type, size, path/reference and viewer authorization.
- Do not log presigned URL query strings or capability tokens.
- Keep signing secrets and S3 credentials server-side.
- Apply cache-control and referrer/security headers to sensitive media responses.
- Test membership removal, block, recall, expired ticket, tampered signature, wrong viewer, oversized upload and missing object.
- Avoid exposing original filenames or sensitive media metadata in public URLs.

## 7. Distributed media recovery proposal

The documents under docs/proposals/distributed-media-storage describe an opt-in storage-node network, erasure coding, shard auditing, recovery and paid re-access. This is a proposal, not an implemented subsystem in the current baseline.

The proposal explicitly prohibits production S3/R2 deletion based solely on elapsed retention or shard acknowledgements. A production deletion decision would require independently verified recovery drills, failure-domain diversity, current audits, rollback and owner go/no-go approval. It also does not authorize real payment or rewards.

## 8. Related documents

- [Media access control](../06-security/MEDIA_ACCESS_CONTROL.md)
- [Distributed media proposal](../proposals/distributed-media-storage/README.md)
- [Data architecture](../02-architecture/DATA_ARCHITECTURE.md)

## Authorization by operation

[Chat route registration](../../backend/cmd/chat/main.go) applies cached session authentication to presign and relay. The [download handler](../../backend/cmd/chat/media_access.go) is mounted directly and verifies the signed viewer ticket itself, then queries current access; clients should not assume a Bearer header substitutes for the ticket. It sends private no-store, no-referrer and nosniff headers and validates the requested Range before opening storage. [Relay](../../backend/cmd/chat/media_upload_relay.go), [cleanup](../../backend/cmd/chat/media_cleanup.go), [media policy helpers](../../backend/internal/mediax/media.go), and [object store](../../backend/internal/objectstore/s3.go) define the rest of the path. The Flutter Web fallback to relay does not convert provider-issued links into revocable Chat download tickets.

## Verification and limitations

Check [upload tickets](../../backend/cmd/chat/media_presign.go#L42), [ranges](../../backend/cmd/chat/media_access.go#L173), no-store and access after group removal. Runtime tests: NOT RUN.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
