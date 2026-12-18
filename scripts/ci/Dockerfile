# syntax=docker/dockerfile:1
# Pin approved base digests explicitly; do not copy an active worktree into this image.
ARG NODE_IMAGE=scratch
ARG GO_IMAGE=scratch
ARG POSTGRES_IMAGE=scratch
FROM ${NODE_IMAGE} AS node
FROM ${GO_IMAGE} AS go
FROM ${POSTGRES_IMAGE}

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
COPY --from=go /usr/local/go /usr/local/go
ARG FLUTTER_VERSION=3.44.0
ARG FLUTTER_COMMIT
ARG PLAYWRIGHT_VERSION=1.64.1
ENV CI=true FLUTTER_SUPPRESS_ANALYTICS=true GOTOOLCHAIN=local \
    PLAYWRIGHT_BROWSERS_PATH=/opt/playwright PATH=/opt/flutter/bin:/usr/local/go/bin:$PATH
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
    && apt-get update \
    && apt-get install -y --no-install-recommends build-essential ca-certificates curl git libglu1-mesa libgtk-3-0 redis-server unzip xz-utils \
    && npx --yes "playwright@$PLAYWRIGHT_VERSION" install --with-deps chromium chrome \
    && npm cache clean --force \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter \
    && test "$(git -C /opt/flutter rev-parse HEAD)" = "$FLUTTER_COMMIT" \
    && flutter --disable-analytics \
    && flutter --version \
    && flutter precache --linux --web
RUN apt-get update \
    && npx --yes "playwright@$PLAYWRIGHT_VERSION" install --with-deps webkit firefox \
    && npm cache clean --force \
    && rm -rf /var/lib/apt/lists/*
ENTRYPOINT []
CMD ["/bin/sh"]
