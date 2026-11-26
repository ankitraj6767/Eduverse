# Next milestone: admins can configure a second school

Acceptance sequence, in dependency order:

1. Prove live sign-in and student registration through Next.js, Keycloak, Java and PostgreSQL. It must not be possible for a registrar of one school to access the other school's directory. Preserve an automated synthetic test.
2. Implement an authenticated, versioned school-brand update endpoint and admin form. Use a distinct permission, transaction-local tenant scope, strict validation, a conflict response for stale edits, and an audit event. Verify the public page and Flutter refresh show the committed brand without an app release.
3. Implement explicit, auditable school membership and role administration. A caller must never grant a permission beyond their own grantable catalog. Fixed permission keys and delegated resource scopes are validated server-side; tenant-authored role labels do not affect access.
4. In parallel with steps 2–3, add Flutter authorization-code PKCE using a dedicated public IdP client, exact platform redirects, secure token storage, school switching, revocation/expiration handling and lock-screen validation. Do not reuse the web client secret. Exercise on Android and use iOS CI for Apple-only validation.
5. Add academic-year and class placement records as prerequisites for enrollment, attendance and guardian access. Each remains separate from global identity and school branding. Add two-school isolation acceptance to each new protected domain.

Do not start production deployment while release gates remain open.
