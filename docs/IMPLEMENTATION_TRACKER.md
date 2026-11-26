# Implementation tracker

The full requirements are in [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md). A checked item does not imply its entire roadmap phase is done.

| Scope | Status | Evidence / remaining |
| --- | --- | --- |
| Phase 0: architecture and contract | Started | Java 21/Spring Boot 3.5, PostgreSQL 17, OIDC boundary, versioned school directory contract. |
| Phase 1: tenant isolation | Initial API slice | Membership and permission checks plus PostgreSQL RLS for student and audit rows. Further tenant resources, scoped permissions, onboarding, role administration and session lifecycle pending. |
| Phase 1: public branding | Initial API slice | Published branding by validated slug; CMS, inheritance, domains and branding administration pending. |
| Phase 2: student directory | Initial API slice | Create and keyset list; no admission, class placement, guardian linking, updates, archives or academic-year rollover yet. |
| Phase 1: web and mobile | In progress | Independently developed clients; cross-surface and actual Keycloak verification pending. |
| Phases 3–8 | Not started | See the requirements and acceptance scenarios. |

Verified locally: four HTTP integration tests passed against PostgreSQL 17.12 using Java 21 and Spring Boot 3.5.16 (real schema and RLS, injected authenticated test subjects). Real Keycloak login remains a separate gate.

Next: integrate the web and Flutter clients with the directory and verify real Keycloak authorization-code login and two-school isolation. Then implement privileged, auditable school configuration and role administration before extending the student lifecycle. Use synthetic fixtures only.
