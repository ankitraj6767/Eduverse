# Security status

The initial API is bearer-only with no ambient cookie authentication. School membership and permission are checked server-side for every student request. Tenant context is transaction-local; PostgreSQL forces RLS, and the non-owner runtime role cannot bypass it. Student creation and its audit record commit in the same transaction. The app identity cannot read, update or delete audit records.

Compose is development-only and binds services to loopback. Never import real students into the development environment. Before release, establish encryption and secret rotation, production-specific database roles and ingress, MFA, resource/field scopes, guardian linkage checks, privacy and retention policies, rate limiting, backup/restore and audit monitoring. Integrations must default off until configured and tested.

School membership invitations use a random one-time credential valid for 24 hours. Only its SHA-256 digest is stored, and the issue response is not cacheable. Redemption matches the authenticated issuer's verified email, not a client-provided identity, and grants no roles. Revocation and redemption are audited; the token and email are not copied to audit rows. Before exposing enrollment publicly, verify OIDC email claims in a real realm, add abuse controls and invitation retention, and keep the token out of URLs, telemetry and server logs.

Guardian invites bind one preselected student to one verified account email and never confer a school-wide role. Staff must establish guardian eligibility before creating a code; matching a verified email does not itself verify custody. A revoked guardian relationship cannot be reopened by redeeming another code. No medical, academic, or financial details are included in the guardian projection.

Platform tenant creation is disabled by default. It requires a trusted issuer realm role and exact operator subject allowlist. Each new school is unpublished and the action grants the operator no membership. A unique owner code is returned once, expires in 24 hours, and can only be claimed by the intended verified owner email. The bootstrap code is a credential, never an ordinary invitation or channel notification.

A student-account invitation does not verify age, custody, or school consent. Authorized staff must verify eligibility before generating an email-bound code. The claimed account is scoped to one student in the school and never receives general directory permissions. Revoked links cannot be reopened by claiming another code.
