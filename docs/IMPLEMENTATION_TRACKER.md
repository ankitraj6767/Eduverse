# Implementation tracker

The full requirements are in [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md). A checked item does not imply its entire roadmap phase is done.

| Scope | Status | Evidence / remaining |
| --- | --- | --- |
| Phase 0: architecture and contract | Started | Java 21/Spring Boot 3.5, PostgreSQL 17, OIDC boundary, versioned school directory contract. |
| Phase 1: tenant isolation | Initial API slice | Membership and permission checks plus PostgreSQL RLS for student and audit rows. Role definitions and grants/revocations are tenant-scoped and audited. Email-bound invite issue/redeem/revoke is available in the API; resource/field-level grants, invitation UX, and broader onboarding and session lifecycle remain pending. |
| Phase 1: public branding | Initial integrated slice | Published branding by validated slug; privileged edits validate settings, protect stale versions and record a same-transaction audit event. CMS, inheritance and domains pending. |
| Phase 2: student directory | Initial API slice | Create and keyset list; initial class placement and roster; no admission, guardian linking, updates, archives or academic-year rollover yet. |
| Phase 1: web | Initial slice | Public school branding, OIDC BFF, permission-aware student directory; typecheck, production build, seven unit tests and seven Chromium fixture tests passed. Role catalog create/edit and grant/revoke controls are included; the API lists active member IDs, and the admin picker and invite UX remain pending. |
| Phase 1: mobile | Initial authenticated slice | Live public branding, debug-only OAuth with PKCE, secure session storage, authorized school selection read-only paginated student directory, and permission-gated academic year, class and paginated roster browsing. Analysis, formatting and 28 Flutter tests passed. Native device sign-in, verified HTTPS callbacks and release builds remain pending. |
| Phase 3: academic catalog | Initial API slice | Audited academic year and class/section list/create. First student placement and paginated class roster are audited and tenant-scoped. Web supports create/list, roster and placements; mobile can browse years and classes. Transfers, promotions and automated rollover remain pending. |
| Attendance | Initial API slice | Authorized daily class marks for placed students, date bounds, optimistic revisions, database isolation and audit history. Explicit attendance permissions are not delegable yet. Teacher scopes, calendar exceptions, corrections workflow and UI pending. |
| Phases 4–8 | Not started | See the requirements and acceptance scenarios. |

Verified locally: twelve HTTP integration tests passed against PostgreSQL 17.12 using Java 21 and Spring Boot 3.5.16 (real schema and RLS, injected authenticated test subjects). One live Chromium test passed with real Keycloak, Next.js, Spring Boot and PostgreSQL: sign-in, published branding for two schools, only one authorized membership, inaccessible other-school workspace, persisted student creation, academic year/class setup, and persisted placement.

Next: member picker and invitation workflow, attendance controls, teacher scopes, and native device testing. Use synthetic fixtures only.
