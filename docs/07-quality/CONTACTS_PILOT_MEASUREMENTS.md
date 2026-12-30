# Contacts pilot measurements

## Local fixture

Measured on 2026-12-30 against commit `6fb0000a` with 100 accepted contacts. The test uses isolated PostgreSQL schema and Redis keys. Each scenario has five warm-up requests and 50 measured requests. Latency covers the in-process HTTP handler and authentication. It excludes network transit. Gzip size uses Go's default gzip writer. Other test processes were running, so latency is indicative only.

| Scenario | HTTP | JSON bytes | Gzip bytes | Handler p95 |
|---|---:|---:|---:|---:|
| Legacy first read | 200 | 15,880 | 925 | 15.41 ms |
| Pilot first read | 200 | 22,367 | 1,876 | 5.66 ms |
| Pilot unchanged, matching ETag | 304 | 0 | 0 | 4.81 ms |
| Pilot after one metadata change | 200 | 22,374 | 1,893 | 6.15 ms |

The changed response is a full page. Delta sync is not implemented. The pilot first response uses more compressed bytes than the legacy response. A 304 still queries and serializes the page before comparing the ETag.

A synthetic Redis stream with 1,000 short contact events used 55,888 bytes according to `MEMORY USAGE`. This does not measure production payloads, throughput or total Redis memory.

## Reproduce

Set `CHATNET_TEST_DATABASE_URL` to a disposable local `test_` database and `CHATNET_TEST_REDIS_ADDR` to a disposable local Redis address. From `backend/`, run:

```sh
go test ./cmd/chat -run '^TestContactsPilotMeasurements$' -count=1 -v
```

## Remaining evidence

Measure app-open requests, 20-second refresh requests, resync counts, client store memory and real network bytes after live Contacts integration. Measure true deltas and stream load with representative payloads. Device and production measurements remain NOT RUN. No performance budget or rollout approval follows from this fixture.


## Live synchronization fixture, 2026-12-30

The same local test measures revision-bound snapshots and deltas. The fixture uses 100 accepted contacts, PostgreSQL and Redis on loopback. Each row uses five warm-up requests and 50 measured requests. Latency covers the authenticated in-process handler, including database and Redis work. It excludes network transit and compression time. Concurrent system load can affect latency.

| Scenario | HTTP | JSON bytes | Gzip bytes | Handler p95 |
|---|---:|---:|---:|---:|
| Legacy first read | 200 | 15,880 | 925 | 9.37 ms |
| Unversioned pilot first read | 200 | 22,367 | 1,876 | 4.02 ms |
| Live first read | 200 | 35,129 | 2,359 | 11.18 ms |
| Live unchanged with ETag | 304 | 0 | 0 | 11.31 ms |
| Live after one metadata change | 200 | 543 | 335 | 8.48 ms |

The first live read is larger than the legacy response. A delta sends one changed contact. The 304 still builds the response before comparing its ETag. These measurements do not establish a latency budget.

The production Redis append script stored 1,000 short contact markers in 60,488 bytes of stream memory. Its 1,000 deduplication keys used another 160,000 bytes. The test measures Redis `MEMORY USAGE`, not total process memory. Stream entries expire after 24 hours and the stream retains at most 1,000 entries. Deduplication keys expire after 48 hours.

Run the command above to reproduce. Real device RAM, network transit, background refresh traffic and production throughput remain NOT RUN. Focused client tests cover pagination, delta application, revocation, session changes and gap recovery. No rollout approval follows from this fixture.
