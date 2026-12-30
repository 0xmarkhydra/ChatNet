# Contacts — supplemental D encoding measurement (2026-12-30)

Historical evidence excerpt relocated verbatim from `docs/07-quality/TRACEABILITY_MATRIX.md` at commit `52c02c7292936b5d80f52fd16a3d2cf3fdb1ff0a`. This records the stated fixture and date; no new measurement or acceptance is implied.

#### Supplemental D encoding measurement (2026-12-30)

Measured actual `httpx.JSON` versus `httpx.EntityList` using the actual Chat `friendConnection` type, deterministic synthetic rows, identical ordered projections, 200 alternating paired samples per size, same Go process (`GOMAXPROCS=2`), `httptest.ResponseRecorder`; gzip measured separately. Test-only overlay outside the checkout; one focused test PASS, no runtime change. This is encoder-only wall time (without HTTP network, database, Redis, client parsing or gzip timing), not AGENT-189's end-to-end API p95.

| Rows | Legacy / entity raw bytes | Legacy / entity gzip bytes | Legacy / entity p50 µs | Legacy / entity p95 µs | Legacy / entity p99 µs | Legacy / entity allocations/op |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | 3 / 75 | 28 / 100 | 0.81 / 3.46 | 5.50 / 12.58 | 9.56 / 228.83 | 11 / 31 |
| 100 | 18,484 / 19,339 | 1,170 / 1,707 | 51.89 / 103.98 | 380.22 / 573.10 | 624.20 / 873.28 | 11 / 133 |
| 1,000 | 185,805 / 195,662 | 10,369 / 15,654 | 824.21 / 1,871.26 | 3,136.73 / 6,697.84 | 5,497.23 / 18,882.76 | 11 / 1,036 |

Conclusion limited to this fixture: the full unversioned snapshot increases encoding time, allocations and compressed response size; at 100 and 1,000 rows gzip is about 46% and 51% larger. No overall speedup claim. Leave rollout gated; AGENT-189 still needs end-to-end initial/unchanged/delta, request count, resync and client/Redis measurements. No budget or acceptance state changed.
