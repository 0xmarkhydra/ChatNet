FROM node:24-alpine AS frontend-build
ARG VITE_JAMENDO_CLIENT_ID
ENV VITE_JAMENDO_CLIENT_ID=${VITE_JAMENDO_CLIENT_ID}
ARG VITE_STORY_REPLY_REFERENCE=0
ENV VITE_STORY_REPLY_REFERENCE=${VITE_STORY_REPLY_REFERENCE}
WORKDIR /src/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY frontend/ ./
COPY backend/cmd/call/translation.go /src/backend/cmd/call/translation.go
COPY backend/cmd/call/main.go /src/backend/cmd/call/main.go
COPY backend/cmd/call/revocations.go /src/backend/cmd/call/revocations.go
COPY backend/cmd/call/call_e2ee.go /src/backend/cmd/call/call_e2ee.go
COPY backend/cmd/chat/groups.go /src/backend/cmd/chat/groups.go
COPY testdata/sse/phase1.json /src/testdata/sse/phase1.json
RUN npm run build \
    && npm run check:pwa \
    && npm run check:session \
    && npm run check:incoming-sound \
    && npm run check:onesignal \
    && npm run check:call-live

FROM golang:1.27.5-alpine AS gateway-build
WORKDIR /src/backend
COPY backend/go.mod ./
RUN go mod download
COPY backend/ ./
RUN CGO_ENABLED=0 GOOS=linux go build -o /out/gateway ./cmd/gateway

FROM alpine:3.20
RUN adduser -D -H app
WORKDIR /app
COPY --from=gateway-build /out/gateway /app/gateway
COPY --from=frontend-build /src/frontend/dist /app/public
ENV STATIC_DIR=/app/public
ENV PORT=8080
USER app
EXPOSE 8080
ENTRYPOINT ["/app/gateway"]
