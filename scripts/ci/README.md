# Stage 1 local CI

Draft for SOCCO-222. This is test infrastructure only; it does not deploy ChatNet or use production accounts. The legacy recipe combines Node 24, Go 1.23, PostgreSQL 16 client tools, Redis, Flutter 3.44.0 and Playwright 1.64.1. It copies only tools between image stages, never the current checkout. It intentionally does not replace the Android-specific toolchain or provision a database service, secrets, Docker socket, hooks, or a signing profile.

## Inspect the runner

From a clean checkout containing the reviewed scripts, verify that your local comparison ref points at the agreed SHA before invoking the runner:

```sh
git rev-parse HEAD origin/main
node --test scripts/ci/stage1-runner.test.mjs
node scripts/ci/stage1-runner.mjs --target origin/main
```

The runner writes one JSON summary to stdout. Exit 0 means all required lanes passed, 1 means a confirmed failure, 2 means blocked or missing evidence. A dirty tree blocks execution; this draft only wires the size adapter when it is present in the exact checkout, and the other lanes deliberately block rather than reuse old evidence. Keep evidence outside Git. A standalone PASS is not an aggregate PASS.

## Build the opt-in toolchain image

Obtain the reviewed linux/amd64 digest references for Node 24 Bookworm, Go 1.23 Bullseye and PostgreSQL 16 Bookworm, plus the full lowercase Git commit for Flutter 3.44.0. Do not substitute mutable tags for the approved digests. The Flutter checkout must match the supplied commit before its setup runs. The candidate pins below resolve the existing recipe's tags to their official linux/amd64 manifests on 2026-12-18; they are not an upgrade or a security approval. The Dockerfile defaults omitted base references to scratch so they cannot silently fall back to a mutable image. An actual build still requires all three real base images and the Flutter commit.

```sh
NODE_IMAGE=docker.io/library/node@sha256:2d5b39aa633d9bf2eab1c6fcff0d76f19f9780a26a51b2619f7c7c65abbacb3d
GO_IMAGE=docker.io/library/golang@sha256:ac43acf601016c46c2ea23e2cdb0606fc4d378911f7edbea9bba5ed439bff86d
POSTGRES_IMAGE=docker.io/library/postgres@sha256:3f9514d13b464ba211d65cc5b5da2d934fd76504ed9f798f84690fc43ad6c65e
FLUTTER_COMMIT=559ffa3f75e7402d65a8def9c28389a9b2e6fe42
```

To validate Dockerfile structure and pinned base metadata without building the toolchain, replace `docker build` below with `docker buildx build --check` and omit `-t chatnet-ci:local`.

With those values in shell variables:

```sh
docker build --platform linux/amd64 -f scripts/ci/Dockerfile \
  --build-arg "NODE_IMAGE=${NODE_IMAGE:?Node digest required}" \
  --build-arg "GO_IMAGE=${GO_IMAGE:?Go digest required}" \
  --build-arg "POSTGRES_IMAGE=${POSTGRES_IMAGE:?PostgreSQL digest required}" \
  --build-arg "FLUTTER_COMMIT=${FLUTTER_COMMIT:?Flutter commit required}" \
  -t chatnet-ci:local scripts/ci
```

This opt-in build requires access to the upstream package and browser repositories. OS packages and browser downloads from those repositories are not yet proven byte-reproducible. Do not set up global hooks or reuse production data, developer browser profiles, or credentials. Use isolated synthetic PostgreSQL/Redis fixtures separately for each tested SHA. The build, image-level toolchain smoke, exact Ubuntu workflow, six-lane acceptance and native Desktop notifications are not implied by the runner's unit tests.
