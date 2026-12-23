# Stage 1 local CI

SOCCO-222. Test infrastructure only: it does not deploy ChatNet, sign builds or use production accounts, secrets or data.

## Lanes

`node scripts/ci/stage1-runner.mjs --target origin/main` runs six lanes on one clean commit:

| Lane | What runs | Needs |
| --- | --- | --- |
| backend | `scripts/ci/go-integration.mjs`: `go vet` and every Go test, integration included, on disposable PostgreSQL + Redis; then `scripts/api-contract-check.mjs`: every `/api` path the Web, Flutter and Electron clients call matches a backend route | Go, PostgreSQL 16 server binaries, `redis-server`, `psql`; or `CI_POSTGRES_URL` + `CI_REDIS_ADDR` for service containers |
| web | `check:i18n`, `lint`, `check:architecture`, `check:tailwind-policy`, `test:unit`, `build` | `npm ci --prefix frontend` |
| mobile | `scripts/mobile-policy-check.mjs`, `flutter pub get --enforce-lockfile`, `flutter analyze --no-fatal-infos`, `flutter test` | Flutter on PATH |
| desktop | `npm --prefix desktop test` | `npm ci --prefix desktop` |
| security | `scripts/ci/security-scan.mjs <target> <sha> --deps`: secrets in added lines, `npm audit` (production deps), `govulncheck` | network access to the npm and Go advisory databases |
| size | `scripts/source-size-check.mjs <target> <sha>`: no new oversized files | Git only |

Use `--lanes size,security` to run a subset. Lanes left out are `NOT RUN`, so only a full run can give an aggregate PASS.

The runner prints one JSON summary on stdout (child output goes to stderr). Exit 0 means every lane passed, 1 a confirmed failure, 2 blocked or missing evidence. A dirty tree blocks every lane, and a lane whose command changes HEAD or dirties the tree is blocked. Script adapters must be committed at the tested SHA. A tool that cannot reach its advisory database counts as BLOCKED, never PASS.

Each adapter also runs alone:

```sh
node --test scripts/ci/*.test.mjs scripts/source-size-check.test.mjs scripts/api-contract-check.test.mjs
node scripts/api-contract-check.mjs
node scripts/ci/go-integration.mjs [--race]          # must not run as root (initdb)
node scripts/ci/security-scan.mjs --all              # full-repo secret baseline
node scripts/source-size-check.mjs origin/main HEAD
```

## Pre-push hook

SOCCO-226. `git config core.hooksPath .githooks` once per clone turns on a gate of about a second before each push: `git diff --check`, the secret scan on added lines and the client/backend API path check, all against the merge base with `origin/main` (`PRE_PUSH_TARGET` changes it). Tests, the size gate and dependency audits stay in the runner and CI. `git push --no-verify` skips the hook on purpose.

## Toolchain image

`scripts/ci/Dockerfile` combines Node 24, Go 1.23, PostgreSQL 16, Redis, Flutter 3.50.0 and Playwright 1.64.1. It copies only tools between image stages, never the checkout. Base images must be pinned by digest; omitted references default to `scratch` so they cannot fall back to a mutable tag. The base image pins below resolve the recipe's tags to official linux/amd64 manifests on 2026-12-18, and the Flutter commit is the 3.50.0 tag on 2026-12-20; they are not a security approval.

```sh
NODE_IMAGE=docker.io/library/node@sha256:2d5b39aa633d9bf2eab1c6fcff0d76f19f9780a26a51b2619f7c7c65abbacb3d
GO_IMAGE=docker.io/library/golang@sha256:ac43acf601016c46c2ea23e2cdb0606fc4d378911f7edbea9bba5ed439bff86d
POSTGRES_IMAGE=docker.io/library/postgres@sha256:3f9514d13b464ba211d65cc5b5da2d934fd76504ed9f798f84690fc43ad6c65e
FLUTTER_COMMIT=ab2912035e160d9cad6306df307576da6128ebdb

docker build --platform linux/amd64 -f scripts/ci/Dockerfile \
  --build-arg "NODE_IMAGE=${NODE_IMAGE:?}" --build-arg "GO_IMAGE=${GO_IMAGE:?}" \
  --build-arg "POSTGRES_IMAGE=${POSTGRES_IMAGE:?}" --build-arg "FLUTTER_COMMIT=${FLUTTER_COMMIT:?}" \
  -t chatnet-ci:local scripts/ci
```

Run the image with the checkout mounted read-only into a fresh copy, as a non-root user, with no Docker socket, hooks, credentials or developer browser profiles. Flutter matches `mobile/Dockerfile` (3.50.0): `mobile/pubspec.lock` was resolved with that SDK, and Flutter 3.44 cannot satisfy it with `--enforce-lockfile`.

## Known gaps

- iOS builds and Android release signing are out of scope for this runner.
- Desktop packaging and native notification smoke tests stay in `desktop-foundation-ci.yml`.
- `TestP008LocalIntegration` needs the local S3 simulator; the interpretation live tests need synthetic audio. Both are reported as known skips.
