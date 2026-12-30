---
document_id: ARC-DIAG-001
title: ChatNet architecture diagrams
version: 1.0.2
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# ChatNet architecture diagrams

## Summary

Eleven Mermaid diagrams for the views in [system architecture section 10](SYSTEM_ARCHITECTURE.md#10-mô-tả-kiến-trúc-theo-isoiecieee-42010): context, containers, two deployment configurations (two diagrams), core data, current and target realtime, client data model, store lifecycle, read flow and write lifecycle. Diagrams marked **Current** describe the source at the baseline. Diagrams marked **Target** are proposals per ADR-0007 to ADR-0009 and are not implemented.

## 1. Scope and audience

Use for onboarding, design review and maintenance checks. Each diagram names its sources. Mermaid renders directly on GitHub. Audience: engineers, architecture reviewers, Operators.

## 2. System context (Current)

```mermaid
flowchart LR
    U([User]) --> WEB[Web / PWA]
    U --> DESK[Desktop Electron]
    U --> MOB[Flutter iOS / Android]
    WEB & DESK & MOB -->|HTTPS REST + SSE| CN[[ChatNet backend]]
    CN --> PG[(PostgreSQL)]
    CN --> RD[(Redis)]
    CN --> S3[(S3 object storage)]
    CN --> LK[LiveKit]
    CN --> OS[OneSignal push]
    CN --> EM[Email provider]
    CN --> AI[AI translation provider]
    WEB & DESK & MOB -->|WebRTC media| LK
```

Sources: [SYSTEM_CONTEXT](SYSTEM_CONTEXT.md), `backend/internal/*` (`objectstore`, `onesignalx`, `mailer`, `redisx`).

## 3. Containers and services (Current)

```mermaid
flowchart TB
    subgraph Clients
        WEB[Web/PWA React]
        DESK[Shared Electron renderer]
        MOB[Flutter]
    end
    GW[Gateway :8080<br/>routes /api/*, SPA fallback]
    subgraph Services[Go services]
        AUTH[Auth :8081]
        CHAT[Chat :8082<br/>SSE /api/events]
        FEED[Feed :8083<br/>Marketplace, Travel]
        TR[Translation :8084]
        CALL[Call :8085]
    end
    WEB & DESK & MOB --> GW
    GW --> AUTH & CHAT & FEED & TR & CALL
    AUTH & CHAT & FEED & CALL & TR --> PG[(PostgreSQL)]
    AUTH & CHAT & FEED & CALL & TR --> RD[(Redis)]
    AUTH & CHAT & FEED --> S3[(S3)]
    AUTH & CHAT & FEED & CALL --> OS[OneSignal]
    AUTH --> EM[Email]
    CALL --> LK[LiveKit]
    TR --> AI[AI provider]
    CHAT -. cross-service table read/write .-> PG
    FEED -. cross-service table read/write .-> PG
```

Sources: default ports in `backend/cmd/gateway/main.go:27–31`, `backend-run.sh`. Dependencies come from `backend/internal/{database,redisx,objectstore,onesignalx,mailer}` imports in each `backend/cmd/<service>`. An import does not prove every call path is active. Cross-service table access is in [SERVICE_DATA_OWNERSHIP](SERVICE_DATA_OWNERSHIP.md). Authorization is enforced in each service, not in the Gateway ([ADR-0006](../09-decisions/0006-per-service-authorization.md)).

<a id="4-triển-khai"></a>
## 4. Deployment

The source has two packaging configurations. Which one production uses needs evidence from the hosting platform.

### 4.1 Docker Compose (Current)

```mermaid
flowchart LR
    H([Host :8080]) --> FE[frontend<br/>Nginx + SPA<br/>Dockerfile.frontend]
    FE -->|/api/ proxy, unbuffered| BE
    subgraph BE[backend container<br/>Dockerfile.backend + backend-run.sh]
        G[gateway :8080] --> A[auth :8081] & C[chat :8082] & F[feed :8083] & T[translate :8084] & K[call :8085]
    end
    BE --> PG[(postgres:16-alpine)]
    BE --> RD[(redis:7-alpine)]
```

Sources: `docker-compose.yml`, `Dockerfile.backend`, `backend-run.sh`, `frontend-nginx.conf.template`.

### 4.2 One image per service (Current in source)

```mermaid
flowchart LR
    I([Ingress]) --> GW[Dockerfile<br/>gateway + static SPA :8080]
    GW -->|AUTH_URL| A[Dockerfile.auth]
    GW -->|CHAT_URL| C[Dockerfile.chat :8082]
    GW -->|FEED_URL| F[Dockerfile.feed]
    GW -->|TRANSLATE_URL| T[Dockerfile.translate]
    GW -->|CALL_URL| K[Dockerfile.call]
```

Sources: `Dockerfile` (builds the frontend and the gateway, `STATIC_DIR=/app/public`), `Dockerfile.chat` (`EXPOSE 8082`), the `*_URL` variables in `backend/cmd/gateway/main.go:27–31`.

## 5. Core data (Current)

```mermaid
erDiagram
    USERS ||--o{ AUTH_SESSIONS : has
    USERS ||--o{ CONVERSATION_MEMBERS : participates
    CONVERSATIONS ||--o{ CONVERSATION_MEMBERS : contains
    CONVERSATIONS ||--o{ MESSAGES : holds
    USERS ||--o{ MESSAGES : sends
    MESSAGES ||--o{ MESSAGE_REACTIONS : has
    MESSAGES ||--o{ MESSAGE_ATTACHMENTS : includes
    USERS ||--o{ FRIEND_CONNECTIONS : "user_low/user_high"
    USERS ||--o{ USER_BLOCKS : blocks
    USERS ||--o{ POSTS : writes
    POSTS ||--o{ COMMENTS : has
    POSTS ||--o{ POST_LIKES : has
    USERS ||--o{ STORIES : posts
    CALL_SESSIONS ||--o{ CALL_PARTICIPANTS : has
```

Source: `backend/internal/database/schema.sql`. Simplified; not every table or `ON DELETE` rule. The full list is in [DATABASE_SCHEMA](../04-backend/DATABASE_SCHEMA.md).

## 6. Current realtime (Current)

```mermaid
sequenceDiagram
    participant C as Web client
    participant CH as Chat service
    participant DB as PostgreSQL
    participant R as Redis Pub/Sub
    C->>CH: GET /api/events?token=... (EventSource)
    CH->>R: SUBSCRIBE user channel
    Note over C,CH: Web opens a second connection from CallManager
    C->>CH: POST send message
    CH->>DB: COMMIT (message_send.go:383)
    Note over CH: If the process dies here, the event is lost
    CH->>R: PUBLISH (message_send.go:403)
    R-->>CH: payload
    CH-->>C: event: update (no id:)
    Note over C: A dropped connection cannot resume.<br/>The client reloads. A 20 s timer reloads conversations<br/>and contacts older than 60 s while the tab is visible.
```

Sources: `backend/cmd/chat/realtime.go:53`, `:102`, `:161`; `frontend/src/app/hooks/useAppRealtime.ts:155–161`, `:466–471`; `frontend/src/features/calls/components/CallManager.tsx:100`.

## 7. Target realtime (Target, ADR-0008)

```mermaid
sequenceDiagram
    participant C as Client (one connection per tab)
    participant CH as Chat service
    participant DB as PostgreSQL
    participant W as Outbox worker
    participant S as Per-user Redis Stream
    C->>CH: POST send message + Idempotency-Key
    CH->>DB: BEGIN, write message + outbox, COMMIT
    W->>DB: read unpublished outbox rows
    W->>S: XADD versioned event
    W->>DB: mark as published
    CH-->>C: id: <stream id><br/>event: update
    Note over C: Connection drops
    C->>CH: GET /api/events + Last-Event-ID
    alt still within the window
        CH-->>C: replay events from the Stream
    else outside the window
        CH-->>C: event: resync (affected scope)
        C->>CH: reload only that scope
    end
```

Typing, presence and upload progress do not go through the Stream; they use TTLs only.

## 8. Client data model (Target, ADR-0007)

```mermaid
flowchart LR
    subgraph Envelope[API response]
        H[has<br/>ID list + revision]
        O[object<br/>kind → id → object + version]
        CHG[changes<br/>append / prepend / remove]
        RM[removed<br/>tombstone deleted/revoked]
        M[meta<br/>nextCursor, syncCursor]
    end
    subgraph Store[Per-session store]
        L[Lists: Has]
        E[Entities: Object]
        ST[State: TTL]
        SY[Sync: cursor, generation]
    end
    H --> L
    CHG --> L
    O --> E
    RM --> E
    RM --> L
    M --> SY
    SSE[SSE presence/typing] --> ST
    L -->|IDs| UI1[Contacts screen]
    L -->|IDs| UI2[Chat screen]
    E -->|same user object| UI1 & UI2
```

One `user` object serves every screen, so a rename updates one place. Viewer-specific relationship objects (`friendConnections`) stay separate from `user`.

## 9. Per-session store lifecycle (Target)

```mermaid
stateDiagram-v2
    [*] --> Empty: sign in
    Empty --> Loading: first load (generation 1)
    Loading --> Ready: applyResponse succeeds
    Loading --> Empty: malformed payload, nothing applied
    Ready --> Loading: refresh / filter change (generation +1)
    Ready --> Ready: SSE event with a newer version
    Ready --> Resync: gap or expired cursor
    Resync --> Ready: reload the affected scope
    Ready --> Disposed: logout / account switch / access lost
    Loading --> Disposed: logout (drop late responses)
    Disposed --> [*]
```

## 10. Read flow (Target)

```mermaid
sequenceDiagram
    participant UI
    participant A as Feature adapter
    participant S as EntityStore
    participant API
    UI->>A: open list
    A->>API: GET /api/v1/entities/... (limit, cursor)
    API-->>A: has + object + meta
    A->>A: check the generation is still current
    A->>S: applyResponse (atomic)
    S-->>UI: watch → render by ID
    UI->>A: reread
    A->>API: GET + If-None-Match
    alt unchanged
        API-->>A: 304
    else changed
        API-->>A: delta: newer objects + changes
        A->>S: applyResponse
    end
    Note over A,API: Missing objects use a bounded POST /resources/batch
```

## 11. Write lifecycle (Target)

```mermaid
flowchart TD
    A[User action] --> B[Create mutation ID]
    B --> C[Client-side validation]
    C --> D[Record inverse patch, pending state]
    D --> E{Optimistic apply safe?}
    E -- Yes --> F[Update store provisionally]
    E -- No --> G
    F --> G[Send request + Idempotency-Key + expected version]
    G --> H{Result}
    H -- 2xx --> I[applyResponse with the authoritative copy]
    H -- 409/412 --> J[Reload or report the conflict]
    H -- other 4xx --> K[Revert the inverse patch]
    H -- Timeout/offline --> L[Keep unconfirmed, reconcile by mutation ID before retrying]
```

Reuses the existing chat outbox (`frontend/src/features/chat/lib/chatOutbox.ts`).

## 12. Verification and limits

Diagrams in sections 2–6 were checked against the named source files at `5e23db61`; files changed by the merge to `a868c2c7` do not affect them. Diagrams in sections 7–11 are proposals. Mermaid rendering on GitHub has not been tried for this version. The production packaging configuration is not established (see [DEPLOYMENT_ARCHITECTURE](DEPLOYMENT_ARCHITECTURE.md)).

## Change history

- 1.0.2 (2026-12-30) — Cross-review fixes: diagram count, polling note.
- 1.0.1 (2026-12-30) — Translated to English; content unchanged.
- 1.0.0 (2026-12-30) — First version: 10 current-state and target diagrams.
