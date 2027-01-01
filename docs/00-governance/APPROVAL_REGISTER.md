---
document_id: GOV-APPR-001
title: ChatNet Document Approval Register
version: 1.1.34
status: Draft
owner: Engineering Governance
baseline_commit: 727a882a29aee992ee24a38c762b259b5398bea3
last_updated: 2027-01-01
normative_basis: "ISO/IEC/IEEE 15289:2019"
---

# ChatNet Document Approval Register

## Summary

This register identifies who approved each document version and when. Approval columns are blank for documents not yet approved. A document moves from `Draft` to `In Review` or `Approved` only when its row records the reviewer, date and decision.

## 1. Rules

- The reviewer is the named **Owner** or a delegate authorized in writing. Authors cannot approve their own changes at integrity levels 3–4 ([V&V section 5](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md#5-mức-toàn-vẹn-và-độ-sâu-vv)).
- Record Approved, Approved with conditions or Rejected. Include conditions and reasons in the notes.
- Approval applies to a **version**. Retain the previous row and add a row for each new version. Never edit an approved row.
- Follow the [V&V plan](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md#bàn-giao-review-tài-liệu). Verify that the SHA matches the scope, distinguish policies and proposals from observed behavior, and assign owners to open risks.
- Document approval does not change product test status. Acceptance cases remain **NOT RUN** until a run record exists.

## 2. Items requiring separate approval

Approval of a document does not imply approval of the following items.

| Item | Record | Action |
|---|---|---|
| Integrity scale and assignments | [V&V section 5](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md#5-mức-toàn-vẹn-và-độ-sâu-vv) | Approve or revise (VV-OPEN-01) |
| Open decisions TBD-01…08 | [SRS section 8.1](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#81-quyết-định-mở-tbd) | Resolve or leave open with an owner |
| Original rationale for ADR-0002 and ADR-0004 | [ADR-0002](../09-decisions/0002-sse-realtime-delivery.md), [ADR-0004](../09-decisions/0004-multi-process-backend-container.md) | Architect completes the Alternatives sections |
| Open operational decisions OPS-OPEN-01…05 | [Maintenance and retirement](../08-operations/MAINTENANCE_AND_RETIREMENT.md#7-nội-dung-chưa-có-và-quyết-định-mở) | Confirm owners and metrics |

### SOVO Mobile scope decision

| Scope | Reviewer | Date | Decision |
|---|---|---|---|
| SOVO Mobile design | Product owner, confirmed during the working session | 2026-12-20 | Approved for design first. Store release and decisions beyond design remain open for the product owner. |

This decision records design scope. Phase 1 still covers Web and PWA.

### AGENT-66 baseline decisions and open gates

| Gate | Record | Decision / status |
|---|---|---|
| Mobile design | [Flutter UI standards](../engineering/FLUTTER_UI_STANDARDS.md#3-token-và-typography), AGENT-66 | Owner decisions recorded 2026-12-23: FigCraft colors; approved outgoing bubble gradient; typography limits. This does not approve runtime or release. |
| P0-1 priority | AGENT-72, [crosswalk](../proposals/SOVO-MOBILE-v1/SOLID-ADR-SRS-CROSSWALK.md) | Roadmap documented; completion of individual phases is not asserted. |
| P0-2 SOLID separation | [Crosswalk, 2026-12-28 decision](../proposals/SOVO-MOBILE-v1/SOLID-ADR-SRS-CROSSWALK.md#quyết-định-ngày-2026-12-28) | Existing Product decision: Sovo first; separate SOLID Slice D after an approved SHA. |
| P0-3 E2EE | AGENT-47, [feature matrix](../proposals/SOVO-MOBILE-v1/E2EE-MOBILE-DECISION.md) | Draft; Product/Security approval pending. E2EE stays disabled. |

## 3. Approval records

### First-release scope decisions (2026-12-30)

Product owner confirmed in project chat at 20:58 ICT; approval applies to release scope only, not implementation, security/legal sign-off or release publication.

| Ticket | Approved decision | Record |
|---|---|---|
| AGENT-145 | Defer Google/Apple; retain email; future matching-email linking requires existing-account authentication. No provider registration in first release. | [Auth 1.3.2](../04-backend/AUTHENTICATION_AND_SESSIONS.md) |
| AGENT-77 | Defer SMS; retain TOTP; no new SMS provider, countries or budget. | [Auth 1.3.2](../04-backend/AUTHENTICATION_AND_SESSIONS.md) |
| AGENT-76 | Defer seller verification; no document/face collection, badge, provider or fees in first release. | [Marketplace 1.1.2](../04-backend/MARKETPLACE.md) |
| AGENT-65 | Product owner confirmed 21:00 ICT: defer new providers, zero incremental provider spend, no new route activation; candidate pricing is research only. | [Provider decision](../proposals/SOVO-MOBILE-v1/DEPENDENCY-ADR.md#agent-65--socco-257--đề-xuất-provider-và-ngân-sách-2026-12-30) |
| AGENT-64 | Product owner confirmed 21:01 ICT: defer stranger matching; 18+ verified companion pilot only after separate approval; trusted position snapshots at most two hours; account deletion stays disabled until retention matrix and written legal/store review. Legal and Security approval remain pending. | [Travel safety scope](../proposals/SOVO-MOBILE-v1/TRV-SCREEN-SPEC.md#agent-64--socco-256--chính-sách-phạm-vi-bản-đầu-2026-12-30) |

This table lists documents with version metadata. Use the [documentation portal](../README.md) to find documents by task.

| ID | Document | Version | Owner | Reviewer | Date | Decision / notes |
|---|---|---|---|---|---|---|
| GOV-AGENT-001 | [Agent Workflow and File Ownership](../00-governance/AGENT_WORKFLOW.md) | 1.0.2 | Engineering Governance | | | |
| GOV-BASE-001 | [Documentation Baseline and Change Control](../00-governance/BASELINE_AND_CHANGE_CONTROL.md) | 2.0.1 | Engineering Governance | | | |
| GOV-DOC-001 | [Document Control](../00-governance/DOCUMENT_CONTROL.md) | 2.0.1 | Engineering Governance | | | |
| GOV-DOC-001 | [Document Control](../00-governance/DOCUMENT_CONTROL.md) | 2.0.2 | Engineering Governance | | | Draft; structural metadata gate documented |
| GOV-TPL-001 | [Document and Verification Record Templates](../00-governance/DOCUMENT_TEMPLATE.md) | 1.0.2 | Engineering Governance | | | |
| GOV-LEG-001 | [Legacy Document Register](../00-governance/LEGACY_DOCUMENT_REGISTER.md) | 1.1.4 | Documentation Workstream | | | Historical mutation reports and active rule reference; review pending |
| GOV-LEG-001 | [Legacy Document Register](../00-governance/LEGACY_DOCUMENT_REGISTER.md) | 1.1.5 | Documentation Workstream | | | Archived API verification evidence; review pending |
| GOV-ARC-LEG-001 | [Legacy Document Register](../archive/README.md) | 1.0.1 | Engineering Governance | | | |
| GOV-ARC-LEG-001 | [Historical document index](../archive/README.md) | 1.0.2 | Engineering Governance | | | Archive scope clarified; review pending |
| GOV-ARC-LEG-001 | [Historical document index](../archive/README.md) | 1.0.3 | Engineering Governance | | | |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.14 | Engineering Governance | | | |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.16 | Engineering Governance | | | Prior draft version retained |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.17 | Engineering Governance | | | New draft rows only; review pending |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.18 | Engineering Governance | | | |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.19 | Engineering Governance | | | |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.20 | Engineering Governance | | | Draft, review pending |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.21 | Engineering Governance | | | Draft; document policy revision registered |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.22 | Engineering Governance | | | Draft; API governance and archive register revisions listed |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.23 | Engineering Governance | | | Draft; current CI and test catalog revisions listed |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.24 | Engineering Governance | | | Draft; Web/PWA and test documentation revisions |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.25 | Engineering Governance | | | Draft; registered ownership clarification |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.26 | Engineering Governance | | | Draft; registered pure domain boundary |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.27 | Engineering Governance | | | Draft; registered owner contract criteria |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.28 | Engineering Governance | | | Draft; registered shared domain guard |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.29 | Engineering Governance | | | Draft; registered shared test result counter |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.30 | Engineering Governance | | | Draft; registered fixture isolation rules |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.31 | Engineering Governance | | | Draft; registered fixture tool readiness |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.32 | Engineering Governance | | | Draft; registered data architecture and migration fact reconciliation |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.33 | Engineering Governance | | | Draft; registered migration 112 documentation |
| GOV-APPR-001 | [ChatNet Document Approval Register](APPROVAL_REGISTER.md) | 1.1.34 | Engineering Governance | | | Draft; registered realtime catalog reconciliation |
| GOV-STD-001 | [Standards Register and Tailoring Profile](../00-governance/STANDARDS_REGISTER.md) | 1.1.3 | Engineering Governance | | | |
| GOV-TERM-001 | [ChatNet Glossary](../00-governance/TERMS_GLOSSARY.md) | 2.0.1 | Engineering Governance | | | |
| PRD-STAT-001 | [ChatNet Feature Status Register](../01-product/FEATURE_STATUS_REGISTER.md) | 2.0.0 | Product and Engineering | | | |
| PRD-STAT-001 | [ChatNet Feature Status Register](../01-product/FEATURE_STATUS_REGISTER.md) | 2.0.1 | Product and Engineering | | | Checked-in draft version; review pending |
| PRD-PROD-001 | [ChatNet Product Overview](../01-product/PRODUCT_OVERVIEW.md) | 2.0.0 | Product and Engineering | | | |
| PRD-PROD-001 | [ChatNet Product Overview](../01-product/PRODUCT_OVERVIEW.md) | 2.0.1 | Product and Engineering | | | Checked-in draft version; review pending |
| REQ-SRS-001 | [ChatNet Software Requirements Specification](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md) | 1.2.5 | Product and Engineering | | | |
| REQ-SRS-001 | [ChatNet Software Requirements Specification](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md) | 1.2.4 | Product and Engineering | | | |
| BA-DOM-001 | [Domain Business and Data Analysis](../01-product/DOMAIN_BUSINESS_ANALYSIS.md) | 0.1.1 | Product and Engineering | | | New |
| UC-CHATNET-001 | [ChatNet Core Use Cases](../01-product/USE_CASES.md) | 1.0.1 | Product and Engineering | | | |
| ARC-DATA-001 | [ChatNet Data Architecture](../02-architecture/DATA_ARCHITECTURE.md) | 2.0.2 | Data and Backend Engineering | | | |
| ARC-DATA-001 | [ChatNet Data Architecture](../02-architecture/DATA_ARCHITECTURE.md) | 2.0.3 | Data and Backend Engineering | | | Draft; source fact reconciliation, review pending |
| ARC-DEP-001 | [ChatNet Deployment Architecture](../02-architecture/DEPLOYMENT_ARCHITECTURE.md) | 2.0.0 | Platform Engineering | | | |
| ARC-DEP-001 | [ChatNet Deployment Architecture](../02-architecture/DEPLOYMENT_ARCHITECTURE.md) | 2.0.1 | Platform Engineering | | | Checked-in draft version; review pending |
| ARC-SYS-001 | [ChatNet System Architecture](../02-architecture/SYSTEM_ARCHITECTURE.md) | 2.0.2 | System Architecture | | | |
| ARC-CTX-001 | [ChatNet System Context](../02-architecture/SYSTEM_CONTEXT.md) | 1.0.3 | System Architecture | | | |
| API-CAT-001 | [ChatNet HTTP API Catalog](../03-interfaces/API_CATALOG.md) | 1.2.0 | Backend Engineering | | | |
| API-CAT-001 | [ChatNet HTTP API Catalog](../03-interfaces/API_CATALOG.md) | 1.2.1 | Backend Engineering | | | |
| API-GOV-001 | [ChatNet API and Event Contract Governance](../03-interfaces/CONTRACT_GOVERNANCE.md) | 1.3.1 | API Architecture | | | |
| API-GOV-001 | [ChatNet API and Event Contract Governance](../03-interfaces/CONTRACT_GOVERNANCE.md) | 1.4.0 | API Architecture | | | Draft; archived historical evidence and documented static checks |
| API-DATA-001 | [Normalized Data Contract Standard](../03-interfaces/DATA_CONTRACT_STANDARD.md) | 0.2.0 | API Architecture | kidounguyen25, project owner (approval delegated in the project chat) | 2026-12-30 | Approved. Replaces DATA_STANDARDS and ENTITY_DATA_BA from PR #633. Implementation status of each item is unchanged. |
| ARC-DIAG-001 | [ChatNet Architecture Diagrams](../02-architecture/ARCHITECTURE_DIAGRAMS.md) | 1.0.2 | System Architecture | | | New |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.1.0 | System Architecture | | | Added front matter |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.1.1 | System Architecture | | | Checked-in draft version; review pending |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.2.0 | System Architecture | | | Draft; ownership rule clarification and modular refactor proposal |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.3.0 | System Architecture | | | Draft; pure domain dependency and shared-source guards |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.4.0 | System Architecture | | | Draft; legacy write family acceptance criteria |
| ARC-OWN-001 | [Table Ownership by Service](../02-architecture/SERVICE_DATA_OWNERSHIP.md) | 1.5.0 | System Architecture | | | Draft; shared pure-domain boundary |
| API-ERR-001 | [ChatNet HTTP Error Catalog](../03-interfaces/ERROR_CATALOG.md) | 1.3.0 | API Architecture | | | |
| EVT-CAT-001 | [ChatNet Realtime Event Catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) | 1.2.0 | Backend Engineering | | | |
| EVT-CAT-001 | [ChatNet Realtime Event Catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) | 1.2.1 | Backend Engineering | | | |
| EVT-CAT-001 | [ChatNet Realtime Event Catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) | 1.2.2 | Backend Engineering | | | Draft; implemented recovery source facts, review pending |
| BE-AUTH-001 | [Authentication and Session Management](../04-backend/AUTHENTICATION_AND_SESSIONS.md) | 1.3.2 | Identity and Backend Engineering | | | |
| BE-OVW-001 | [ChatNet Backend Overview](../04-backend/BACKEND_OVERVIEW.md) | 1.2.0 | Backend Engineering | | | |
| BE-CALL-001 | [Calls and Live Translation](../04-backend/CALLS_AND_TRANSLATION.md) | 1.1.0 | Realtime and Backend Engineering | | | |
| BE-CHAT-001 | [Messaging, Conversations and Groups](../04-backend/CHAT_AND_GROUPS.md) | 1.2.0 | Messaging Engineering | | | |
| DB-MIG-001 | [ChatNet Database Migration Process](../04-backend/DATABASE_MIGRATIONS.md) | 1.2.0 | Data and Backend Engineering | | | |
| DB-MIG-001 | [ChatNet Database Migration Process](../04-backend/DATABASE_MIGRATIONS.md) | 1.2.1 | Data and Backend Engineering | | | |
| DB-MIG-001 | [ChatNet Database Migration Process](../04-backend/DATABASE_MIGRATIONS.md) | 1.2.2 | Data and Backend Engineering | | | Draft; migration safeguards and source facts, review pending |
| DB-MIG-001 | [ChatNet Database Migration Process](../04-backend/DATABASE_MIGRATIONS.md) | 1.2.3 | Data and Backend Engineering | | | Draft; migration 112 and fixture verification boundary, review pending |
| DB-SCHEMA-001 | [ChatNet Database Schema](../04-backend/DATABASE_SCHEMA.md) | 1.2.0 | Data and Backend Engineering | | | |
| DB-SCHEMA-001 | [ChatNet Database Schema](../04-backend/DATABASE_SCHEMA.md) | 1.2.1 | Data and Backend Engineering | | | |
| BE-ID-001 | [Identity, Profile, Contacts and Blocking](../04-backend/IDENTITY_AND_CONTACTS.md) | 1.1.1 | Identity and Backend Engineering | | | |
| BE-ID-001 | [Identity, Profile, Contacts and Blocking](../04-backend/IDENTITY_AND_CONTACTS.md) | 1.1.0 | Identity and Backend Engineering | | | |
| BE-MKT-001 | [Marketplace Backend Foundation](../04-backend/MARKETPLACE.md) | 1.1.2 | Commerce Engineering | | | |
| BE-MEDIA-001 | [ChatNet Media Storage and Access](../04-backend/MEDIA_STORAGE.md) | 1.2.0 | Backend and Security Engineering | | | |
| PRD-ECON-001 | [Point and Coin Product Specification](../04-backend/POINT_COIN_PRODUCT_SPEC.md) | 1.1.0 | Product and Finance | | | |
| BE-FEED-001 | [Social Feed, Stories and Moderation](../04-backend/SOCIAL_FEED.md) | 1.2.0 | Social Platform Engineering | | | |
| BE-FEED-001 | [Social Feed, Stories and Moderation](../04-backend/SOCIAL_FEED.md) | 1.2.1 | Social Platform Engineering | | | |
| BE-TRAVEL-001 | [Travel Passport](../04-backend/TRAVEL_PASSPORT.md) | 1.1.0 | Social Platform Engineering | | | |
| BE-TRAVEL-PRIVATE-001 | [Private Journey API](../04-backend/TRAVEL_PRIVATE_API.md) | 1.0.0 | Backend Engineering | | | |
| UX-STD-001 | [Sovo Design System and Accessibility](../05-clients/DESIGN_SYSTEM_AND_ACCESSIBILITY.md) | 1.1.0 | Product Design and Frontend Engineering | | | |
| DESK-ARC-001 | [Sovo Desktop Electron Architecture](../05-clients/DESKTOP_ELECTRON.md) | 1.1.0 | Desktop Engineering | | | |
| WEB-ARC-001 | [ChatNet Frontend Architecture](../05-clients/FRONTEND_ARCHITECTURE.md) | 1.1.2 | Web Engineering | | | |
| WEB-ARC-001 | [ChatNet Frontend Architecture](../05-clients/FRONTEND_ARCHITECTURE.md) | 1.1.1 | Web Engineering | | | |
| MOB-ARC-001 | [ChatNet Flutter Client](../05-clients/MOBILE_FLUTTER.md) | 1.1.2 | Mobile Engineering | | | |
| MOB-ARC-001 | [ChatNet Flutter Client](../05-clients/MOBILE_FLUTTER.md) | 1.1.1 | Mobile Engineering | | | |
| WEB-PWA-001 | [ChatNet Web and PWA](../05-clients/WEB_PWA.md) | 1.1.0 | Web Engineering | | | |
| WEB-PWA-001 | [ChatNet Web and PWA](../05-clients/WEB_PWA.md) | 1.2.0 | Web Engineering | | | Draft; explicit cache policy and first-use offline compatibility |
| PRIV-AI-001 | [AI and Call Translation Privacy](../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md) | 1.1.0 | Privacy and Realtime Engineering | | | |
| SEC-E2EE-001 | [ChatNet E2EE and MLS Status](../06-security/E2EE_MLS_STATUS.md) | 1.1.0 | Cryptography and Security Engineering | | | |
| SEC-ID-001 | [Identity, Privacy and Blocking Security Policy](../06-security/IDENTITY_PRIVACY_AND_BLOCKING.md) | 1.1.0 | Security and Identity Engineering | | | |
| SEC-MEDIA-001 | [ChatNet Media Access Control and Revocation](../06-security/MEDIA_ACCESS_CONTROL.md) | 1.1.0 | Security and Backend Engineering | | | |
| SEC-OVW-001 | [ChatNet Security Architecture Overview](../06-security/SECURITY_OVERVIEW.md) | 1.1.0 | Security Engineering | | | |
| SEC-THREAT-001 | [ChatNet Threat Model](../06-security/THREAT_MODEL.md) | 1.1.2 | Security Engineering | | | |
| SEC-THREAT-001 | [ChatNet Threat Model](../06-security/THREAT_MODEL.md) | 1.1.1 | Security Engineering | | | |
| QA-ACC-001 | [Acceptance Cases by Requirement](../07-quality/ACCEPTANCE_CASES.md) | 1.1.0 | Quality Engineering | | | |
| QA-CI-001 | [ChatNet CI and Quality Gates](../07-quality/CI_QUALITY_GATES.md) | 1.2.0 | Build and Quality Engineering | | | |
| QA-CI-001 | [ChatNet CI and Quality Gates](../07-quality/CI_QUALITY_GATES.md) | 1.3.0 | Build and Quality Engineering | | | Draft; existing backend CI inventory gate documented |
| QA-CI-001 | [ChatNet CI and Quality Gates](../07-quality/CI_QUALITY_GATES.md) | 1.4.0 | Build and Quality Engineering | | | Draft; built-worker loopback browser gate |
| QA-DESK-SMOKE-001 | [Windows Desktop Smoke Test](../07-quality/DESKTOP-WINDOWS-SMOKE.md) | 1.0.0 | Quality Engineering | | | |
| QA-DOC-BASE-001 | [Historical Documentation Audit at 16071abb](../archive/quality/DOCS_BASELINE_AUDIT.md) | 1.0.1 | Build and Quality Engineering | | | |
| QA-PLAN-001 | [ChatNet Quality Assurance Plan](../07-quality/QUALITY_ASSURANCE_PLAN.md) | 1.1.0 | Quality Engineering | | | |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.1.0 | Quality Engineering | | | |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.2.0 | Quality Engineering | | | Draft; static checks and full Go job command inventory |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.3.0 | Quality Engineering | | | Draft; PWA browser smoke command and scope |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.4.0 | Quality Engineering | | | Draft; shared Go result counter and incomplete-result gate |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.5.0 | Quality Engineering | | | Draft; disposable fixture isolation and non-destructive creation |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.6.0 | Quality Engineering | | | Draft; fixture tool readiness preflight |
| QA-CAT-001 | [ChatNet Test and Check Catalog](../07-quality/TEST_CATALOG.md) | 1.7.0 | Quality Engineering | | | Draft; align CI fixture and mock-storage gates |
| QA-TDOC-001 | [ChatNet Test Records and Templates](../07-quality/TEST_DOCUMENTATION.md) | 1.1.0 | Quality Engineering | | | |
| QA-STRAT-001 | [ChatNet Test Strategy](../07-quality/TEST_STRATEGY.md) | 1.1.0 | Quality Engineering | | | |
| QA-TRACE-001 | [ChatNet Traceability Matrix](../07-quality/TRACEABILITY_MATRIX.md) | 1.1.4 | Quality Engineering | | | |
| QA-TRACE-001 | [ChatNet Traceability Matrix](../07-quality/TRACEABILITY_MATRIX.md) | 1.1.5 | Quality Engineering | | | |
| QA-TRACE-001 | [ChatNet Traceability Matrix](../07-quality/TRACEABILITY_MATRIX.md) | 1.1.6 | Quality Engineering | | | |
| QA-TRACE-001 | [ChatNet Traceability Matrix](../07-quality/TRACEABILITY_MATRIX.md) | 1.1.7 | Quality Engineering | | | Draft, review pending |
| VV-PLAN-001 | [ChatNet Verification and Validation Plan](../07-quality/VERIFICATION_AND_VALIDATION_PLAN.md) | 1.2.0 | Quality and Systems Engineering | | | |
| OPS-DEPLOY-001 | [ChatNet Deployment and Operations](../08-operations/DEPLOYMENT_AND_OPERATIONS.md) | 1.2.2 | Platform Engineering | | | |
| OPS-DEPLOY-001 | [ChatNet Deployment and Operations](../08-operations/DEPLOYMENT_AND_OPERATIONS.md) | 1.2.3 | Platform Engineering | | | |
| OPS-ENV-001 | [ChatNet Environment Configuration](../08-operations/ENVIRONMENT_CONFIGURATION.md) | 1.2.0 | Platform Engineering | | | |
| OPS-ENV-001 | [ChatNet Environment Configuration](../08-operations/ENVIRONMENT_CONFIGURATION.md) | 1.2.1 | Platform Engineering | | | |
| OPS-DEV-001 | [Local Development for ChatNet](../08-operations/LOCAL_DEVELOPMENT.md) | 1.2.0 | Platform Engineering | | | |
| OPS-MAINT-001 | [ChatNet Maintenance, Recovery and Retirement](../08-operations/MAINTENANCE_AND_RETIREMENT.md) | 1.1.0 | Platform Engineering | | | |
| OPS-INDEX-001 | [ChatNet Operations and Releases](../08-operations/README.md) | 1.2.0 | Platform Engineering | | | |
| OPS-REL-001 | [Release Management and Rollback](../08-operations/RELEASE_MANAGEMENT.md) | 1.1.3 | Platform Engineering | | | |
| OPS-REL-001 | [Release Management and Rollback](../08-operations/RELEASE_MANAGEMENT.md) | 1.1.2 | Platform Engineering | | | |
| ADR-0001 | [Electron for the First Desktop Release](../09-decisions/0001-electron-desktop-shell.md) | 1.0.2 | Desktop Architecture | | | |
| ADR-0002 | [SSE and Redis Pub/Sub for Realtime Chat Updates](../09-decisions/0002-sse-realtime-delivery.md) | 1.0.3 | System Architecture | | | |
| ADR-0003 | [Server-Side Storage of AI Provider Keys](../09-decisions/0003-server-side-ai-provider-secrets.md) | 1.0.2 | System Architecture | | | |
| ADR-0004 | [Multiple Go Services in One Container Behind Gateway](../09-decisions/0004-multi-process-backend-container.md) | 1.0.4 | Platform Engineering | | | |
| ADR-0005 | [Opt-In MLS E2EE Pilot Disabled by Default](../09-decisions/0005-mls-e2ee-opt-in-pilot.md) | 1.0.2 | Cryptography and Security Engineering | | | |
| ADR-0006 | [Per-Service Authorization and Gateway Routing](../09-decisions/0006-per-service-authorization.md) | 1.0.2 | System Architecture | | | |
| ADR-0007 | [Normalized Has, Object, State, Sync Contract](../09-decisions/0007-normalized-entity-contract.md) | 0.2.0 | System Architecture | kidounguyen25, project owner (approval delegated in the project chat) | 2026-12-30 | Accepted decision |
| ADR-0008 | [SSE Resume with Redis Streams and a Transactional Outbox](../09-decisions/0008-realtime-resume-and-outbox.md) | 0.2.0 | System Architecture | kidounguyen25, project owner (approval delegated in the project chat) | 2026-12-30 | Accepted decision |
| ADR-0009 | [Cursor Pagination Standard](../09-decisions/0009-cursor-pagination-standard.md) | 0.2.0 | API Architecture | kidounguyen25, project owner (approval delegated in the project chat) | 2026-12-30 | Accepted decision |
| ADR-INDEX-001 | [Architecture Decision Records](../09-decisions/README.md) | 1.2.2 | System Architecture | | | |

### Sovo Mobile review evidence

| Recorded | Reviewer | Source | Limitations |
|---|---|---|---|
| 2026-12-20 | Unverified against the original transcript | [Sovo Mobile review summary](https://github.com/0xmarkhydra/ChatNet/commit/f4ff5cca366093aea9cb2f3492a8076d3f2be73b) | Documentation and source review only. No execution, tests or builds. SVG files were unopened and FigCraft was unverified. Original transcript unavailable. |

This row records available evidence. The owner’s approval decision remains blank.

## 4. Previous versions

| ID | Document | Version | Owner | Reviewer | Date | Decision / notes |
|---|---|---|---|---|---|---|
| GOV-LEG-001 | [Legacy Document Register](../00-governance/LEGACY_DOCUMENT_REGISTER.md) | 1.0.0 | Documentation Workstream | | | |
| GOV-LEG-001 | [Legacy Document Register](../00-governance/LEGACY_DOCUMENT_REGISTER.md) | 1.1.3 | Documentation Workstream | | | |

## Change history

- 1.1.34 (2027-01-01) - Synchronized realtime catalog draft 1.2.2; existing approval decisions unchanged.

- 1.1.33 (2027-01-01) - Synchronized migration draft 1.2.3; existing approval decisions unchanged.

- 1.1.32 (2027-01-01) — Registered draft data architecture and migration source reconciliation; no approval decisions changed.

- 1.1.31 (2026-12-31) — Registered fixture tool readiness; prior approval records unchanged.
- 1.1.30 (2026-12-31) — Registered fixture isolation rules; prior approval records unchanged.
- 1.1.29 (2026-12-31) — Registered shared Go test result policy; prior approval records unchanged.
- 1.1.28 (2026-12-31) — Registered the shared pure-domain guard; prior approval records unchanged.
- 1.1.27 (2026-12-31) — Registered proposed owner contract acceptance criteria; prior approval records unchanged.
- 1.1.26 (2026-12-31) — Registered the draft pure domain boundary; prior approval records unchanged.
- 1.1.25 (2026-12-31) — Registered the draft ownership clarification; prior approval records unchanged.

- 1.1.24 (2026-12-31) — Registered draft Web/PWA, CI and test catalog revisions; prior approval records unchanged.

- 1.1.23 (2026-12-31) — Registered draft CI and test catalog revisions; prior approval records unchanged.

- 1.1.22 (2026-12-31) — Registered draft API governance and legacy evidence register revisions; prior approval records unchanged.

- 1.1.21 (2026-12-31) — Registered the draft document-control gate revision; prior approval records unchanged.

- 1.1.20 (2026-12-31) — Recorded the reconciled Contacts traceability draft; prior rows and approval decisions remain unchanged.

- 1.1.19 (2026-12-31) — Reconciled parallel C and Solid draft version records. Retained prior approval evidence and archived historical reports; recorded five changed API, event, database and operations drafts with new versions. No new approvals.

- 1.1.18 (2026-12-31) — Recorded draft revisions for Feed receipt safeguards, environment rollout gating and historical measurement relocation. No decision or approval changed.

- 1.1.17 (2026-12-31) — Added draft version records for the archive index, legacy register, this register, and four existing checked-in drafts missing their current-version rows. Existing approval decisions remain unchanged.

- 1.1.16 (2026-12-30) — Synchronized client, security and operations drafts for the integrated Contacts pilot. Approval status is unchanged.
- 1.1.15 (2026-12-30) — Synchronized draft SRS and traceability versions. Approval decisions remain unchanged.

- 1.1.14 (2026-12-30) — Synchronized trace version with focused Flutter Contacts evidence; no change to acceptance approval.
- 1.1.13 (2026-12-30) — Synchronized supplemental encoder measurement trace version; no acceptance approval changes.
- 1.1.12 (2026-12-30) — Recorded Product approval of AGENT-64 first-release safety principles; legal/store and deletion activation remain pending.
- 1.1.11 (2026-12-30) — Recorded the owner's AGENT-65 decision to defer new providers at zero incremental vendor spend.
- 1.1.10 (2026-12-30) — Recorded explicit first-release scope approval for AGENT-145, AGENT-77 and AGENT-76; document approval status unchanged.
- 1.1.9 (2026-12-30) — Synchronized Auth and Marketplace draft versions; AGENT-145/77/76 decisions await owner approval.
- 1.1.8 (2026-12-30) — Synchronized SRS and traceability versions for AGENT-190; no acceptance decisions changed.
- 1.1.7 (2026-12-30) — Synchronized current operations document versions for the proposed Contacts pilot plan; no rollout approval.
- 1.1.6 (2026-12-30) — Recorded AGENT-66 existing design and baseline decisions, with E2EE approval explicitly pending.
- 1.1.5 (2026-12-30) — Named the approving reviewer, narrowed the blank-column rule, and synced ADR-INDEX-001 to 1.2.2.
- 1.1.4 (2026-12-30) — Recorded approval of DATA_CONTRACT_STANDARD and ADR-0007 to ADR-0009 by delegation of the project owner.
- 1.1.3 (2026-12-30) — Bumped GOV-LEG-001 to 1.1.3 after AGENTS.md was pointed to DATA_CONTRACT_STANDARD.
- 1.1.2 (2026-12-30) — Consolidated duplicate Sovo Mobile review evidence, added four missing records and synchronized current versions with document metadata. Approval decisions remain unchanged.

- 1.1.1 (2026-12-30) — Translated the document into English.

- 1.0.2 (2026-12-20) — Recorded the SOVO Mobile design scope decision.
- 1.0.3 (2026-12-20) — Recorded the source and limitations of the Sovo Mobile review summary.
- 1.1.0 (2026-12-30) — Updated versions of rewritten documents. Added BA-DOM-001, API-DATA-001 and ADR-0007 through ADR-0009. Extended the list through TBD-08.

- 1.0.1 (2026-11-19) — Added missing index entries and tracked new versions without changing approvals.

- 1.0.0 (2026-11-19) — Initial draft. No approvals recorded.
