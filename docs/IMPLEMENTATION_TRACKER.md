# Implementation tracker

The full requirements are in [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md). A checked item does not imply its entire roadmap phase is done.

| Scope | Status | Evidence / remaining |
| --- | --- | --- |
| Phase 0: architecture and contract | Started | Java 21/Spring Boot 3.5, PostgreSQL 17, OIDC boundary, versioned school directory contract. |
| Phase 1: tenant isolation | Initial API slice | Membership and permission checks plus PostgreSQL RLS for student and audit rows. Role definitions and grants/revocations are tenant-scoped and audited. Resource/field-level grants, onboarding, membership provisioning and session lifecycle remain pending. |
| Phase 1: public branding | Initial integrated slice | Published branding by validated slug; privileged edits validate settings, protect stale versions and record a same-transaction audit event. CMS, inheritance and domains pending. |
| Phase 2: student directory | Initial API slice | Create and keyset list; no admission, class placement, guardian linking, updates, archives or academic-year rollover yet. |
| Phase 1: web | Initial slice | Public school branding, OIDC BFF, permission-aware student directory; typecheck, production build, five unit tests and five Chromium fixture tests passed. Role catalog create/edit is included. |
| Phase 1: mobile | Initial public slice | Flutter school lookup with live brand configuration and native Android/iOS project files. Analysis, formatting and 8 Flutter tests passed. Protected operations and native release builds remain pending. |
| Phase 3: academic catalog | Initial API slice | Audited academic year and class/section list/create. Student placement, promotions, attendance and web/mobile academic screens pending. |
| Phases 4–8 | Not started | See the requirements and acceptance scenarios. |

Verified locally: eight HTTP integration tests passed against PostgreSQL 17.12 using Java 21 and Spring Boot 3.5.16 (real schema and RLS, injected authenticated test subjects). One live Chromium test passed with real Keycloak, Next.js, Spring Boot and PostgreSQL: sign-in, published branding for two schools, only one authorized membership, inaccessible other-school workspace, and persisted student creation.

Next: verify real Keycloak authorization-code login and two-school isolation on the integrated web/backend/database, verify Android and iOS builds, then implement protected Flutter session and school selection. Finish the role catalog web UI and membership provisioning, then extend the student lifecycle. Use synthetic fixtures only.
