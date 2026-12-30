---
document_id: OPS-DEV-001
title: Local Development
version: 1.2.0
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Local Development

## Summary

Confirm the target API, database and Redis namespace before generating test data.

## 1. Scope and audience

Operators, service owners and release engineers. Source reference: [docker-compose.yml:2](../../docker-compose.yml#L2).

## 2. Docker Compose

Review the [Compose definition](../../docker-compose.yml#L1) and [environment settings](ENVIRONMENT_CONFIGURATION.md). Validate locally with `docker compose config --quiet`. Start the intended isolated stack with `docker compose up --build`. Stop with `docker compose down` to retain volumes.

**Data loss warning:** `make reset` and `docker compose down -v` delete local volume data. The [migration runner](../04-backend/DATABASE_MIGRATIONS.md) does not require a volume reset.

## 3. Component commands

| Component | Working directory and commands |
|---|---|
| Go | In backend/ run `go test ./...`. Provide disposable PostgreSQL and Redis for integration tests. |
| React | In frontend/ run `npm ci`, `npm run dev`, `npm run lint`, `npm run check:architecture`, `npm run test:unit` and `npm run build`. CI uses Node 24. |
| Electron | Install frontend and desktop dependencies. In desktop/ run `npm run dev:web` and `npm run dev` in separate terminals. Use `npm test` or `npm run check`. |
| Flutter | In mobile/ run `flutter pub get`, `flutter analyze` and `flutter test`. Check [SDK constraints](../../mobile/pubspec.yaml#L22). |

## 4. Confirm the destination

The [React build default](../../docker-compose.yml#L78) can select the cloud even when [Nginx](../../docker-compose.yml#L84) points at a local service. Inspect the effective origin using a harmless read before test mutations. Separate demo and authenticated data.

## Verification and limitations

Record tool versions, selected origin and test data boundaries. Local startup and device verification: NOT RUN.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
- 1.1.0 (2026-12-15) — Clarified the Compose React API origin and Flutter Web distinction.
