---
document_id: PRD-PROD-001
title: ChatNet product overview
version: 2.0.1
status: Draft
owner: Product and Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29148:2018"
---

# ChatNet product overview

## Summary

ChatNet (Sovo) combines multilingual messaging, a social network and travel journeys. Two product lines are active: Web/PWA (with Desktop sharing the renderer) and the Flutter iOS/Android app, which is being built to a release candidate. The product targets many users, so the architecture must scale, reduce server load, save bandwidth and limit duplicated data.

## 1. Scope and audience

Describes the product, its boundaries, stakeholders and principles. Testable requirements are in the [SRS](SOFTWARE_REQUIREMENTS_SPECIFICATION.md). Audience: every project member.

## 2. Product summary

Main capabilities:

- Identity, sessions, profile, trusted contacts.
- Direct conversations, groups, channels; messages, attachments, reactions, pins, scheduled messages, quick replies, stickers.
- Contacts, friend requests, discovery, privacy, blocking.
- Feed, posts, comments, mentions, stories, topics, communities.
- Places, reviews, Travel Passport, trips, journals, shared expenses, badges.
- Voice and video calls over LiveKit, live call translation.
- Text and UI translation (vi, en, zh, ja, ko).
- Notifications, push, PWA.
- Marketplace foundation.
- Opt-in E2EE/MLS pilot.

Source presence does not mean a feature is complete, deployed or production-ready. See the [feature status register](FEATURE_STATUS_REGISTER.md).

## 3. Product boundary

| Surface | Evidence | How to read the status |
|---|---|---|
| Web | `frontend/`, React + TypeScript + Vite | Primary application |
| PWA | PWA scripts, service worker, push | Source present; per-browser and per-device acceptance is separate |
| Desktop | `desktop/`, Electron Main/Preload, shared frontend build | Shell source present; release readiness is checked separately |
| Flutter | `mobile/`, Flutter/Dart, five tabs Chat, Contacts, Explore, Feed, Profile | Being built to an RC (owner approval 2026-12-22). Design follows `docs/design/ChatNet-Mobile.figcraft`. Store release is an owner decision. |
| Backend | `backend/cmd/*`, `backend/internal/*` | Go services |
| External capabilities | PostgreSQL, Redis, S3, LiveKit, OneSignal, email, AI | Availability depends on environment configuration |

<a id="4-stakeholder"></a>
## 4. Stakeholders

| Stakeholder | Main concerns |
|---|---|
| End user | Reliable messaging, identity, privacy, notifications, an easy UI, low mobile data use |
| Group owner / moderator | Membership, governance, channels, invites, moderation |
| Product owner | Scope, feature status, policy, release decisions, mobile design |
| Backend engineer | API contracts, data integrity, authorization, service operations, scalability |
| Client engineer | Responsiveness, offline behavior, platform capabilities, accessibility, consistent data across screens |
| QA | Requirement coverage, reproducible tests, evidence |
| Security reviewer | Trust boundaries, keys, privacy, media access, abuse controls |
| Operator | Configuration, availability, deployment, observability, recovery |

<a id="5-nguyên-tắc-sản-phẩm"></a>
## 5. Product principles

1. Server-side authorization is authoritative for protected data and actions.
2. Client UI state does not replace server policy.
3. Blocking and privacy are enforced in every service involved, not only hidden in the UI.
4. E2EE is never claimed without verified cryptographic and lifecycle guarantees.
5. Translating participant audio needs explicit consent and server-side provider keys.
6. Order state and payment state are separate.
7. Experimental and proposed features are always clearly labeled.
8. Claims about tests, deployment and production need evidence.
9. Data is stored once and used in many places. Clients cache per session and load only what is missing or changed ([ADR-0007](../09-decisions/0007-normalized-entity-contract.md)).

<a id="6-ngoài-phạm-vi-baseline"></a>
## 6. Outside the baseline

- Production E2EE and group/device rekey.
- Distributed peer storage and paid media re-access.
- AI-first seller flows.
- Real-money payments, Coin/Point ledgers, payouts, financial reconciliation.
- A signed Desktop update channel and full release acceptance.
- Flutter app store release.

## 7. Related documents

[SRS](SOFTWARE_REQUIREMENTS_SPECIFICATION.md) · [Use cases](USE_CASES.md) · [Domain analysis](DOMAIN_BUSINESS_ANALYSIS.md) · [Feature status register](FEATURE_STATUS_REGISTER.md) · [System context](../02-architecture/SYSTEM_CONTEXT.md)

## 8. Verification and limits

The capability list was checked against `backend/cmd/*`, `frontend/src/features/*` and `mobile/lib/features/*` at `5e23db61`. UI languages follow the i18n policy in `AGENTS.md`. No acceptance was run.

## Change history

- 2.0.1 (2026-12-30) — Translated to English; content unchanged.
- 2.0.0 (2026-12-30) — Rewritten for `5e23db61`. Added Flutter RC, Travel, places, the data principle (item 5.9).
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
