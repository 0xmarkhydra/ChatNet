# Historical C entity/realtime file assignments (2026-12-30)

Preserved from `docs/engineering/AGENT_FILE_OWNERSHIP.md` at `f4e653d040d7594a6b073527f3f1f5c36c1962c0`. This is a historical task assignment, not current authority to work on or merge any branch.

## Integrated entity and realtime work

The project owner authorized integration into `nguyentoanC`. The shared root and `main` remain outside this integration. This table records file boundaries and acceptance order for AGENT-179 through AGENT-195.

| Work | File boundary | Prerequisite and integration check |
|---|---|---|
| 192 | `docs/09-decisions/0007-*` through `0009-*`, `docs/03-interfaces/DATA_CONTRACT_STANDARD.md` | Approve the contract before implementation. |
| 179, 180 | `backend/internal/database/migrations/108_*`, `109_*`, matching rollback files, `migrate.go` | Reserve 108 for object versions and 109 for the outbox. Verify migrations on a database copy. |
| 181, 183, 184, 185, 187 | `backend/cmd/chat/`, `backend/internal/httpx/`, `docs/03-interfaces/openapi.json`, `realtime.asyncapi.json` | 181 follows 180. 183 and the error catalog precede 185. 187 requires 179. Verify authorization, ordering and inventory. |
| 182, 186, 194 | `frontend/src/app/hooks/`, `frontend/src/shared/api/`, Contacts client files, `mobile/lib/core/api/`, Contacts state files | 182 uses the shared connection. 186 follows 188. 194 follows 181, 182, 185, 186 and 188. Verify session isolation and reconnect. |
| 188, 189 | Shared contract fixtures and platform tests | 188 follows 192. 189 requires the Contacts route and live store. Historical pilot evidence is in `docs/archive/quality/CONTACTS_PILOT_MEASUREMENTS.md`; record new measurements in task/PR evidence, not by editing the historical report. Record unmeasured scenarios as NOT RUN. |
| 190, 191 | API, error and realtime catalogs, database schema, SRS, traceability matrix, operations documents | Publish error codes before 184. Reconcile documents after implementation and measurements. Verify inventory and links before rollout approval. |
| 193, 195 | This file and the QA baseline report | Integrate A through E into the authorized branch. Run inventory and backend, Web and mobile gates. Record remaining checks separately. |

Migration 110 is reserved for Contacts metadata versions and pagination indexes. Check the migration directory and other active work before reserving another number. Keep one writer per file, including the shared API specifications.
