# Known limitations

Eduverse is under development and is not deployed. The current implementation supports published school branding, protected role management for existing members, a student directory with name edits, per-school attendance settings, initial class placement and audited web attendance and mobile attendance viewing.

School membership invitations can be issued and redeemed on the web but do not send email or create identity provider accounts. Classroom-limited staff access is available in web and Flutter; class assignment administration is API-only. Guardian linking and revocation are API-only; identity email verification is not proof of custody. Admissions pipeline configuration, intake and decisions are API-only. Public enrollment and case-to-student conversion are not yet available. Transfers, academic rollover, file storage, email, payments, push notifications, secure offline sync, reporting and operational integrations are not enabled. Mobile sign-in is debug-only pending verified HTTPS callbacks, device integration tests and release signing.

Use synthetic data only. Do not import real school records or publish production services while release gates remain open.
