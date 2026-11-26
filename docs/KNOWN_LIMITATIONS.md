# Known limitations

Eduverse is under development and is not deployed. The current implementation supports published school branding, protected role management for existing members, a student directory with name edits, per-school attendance settings, initial class placement and audited web attendance and mobile attendance viewing.

School membership invitations can be issued and redeemed on the web but do not send email or create identity provider accounts. Classroom-limited staff access is available in web and Flutter; class assignment administration is API-only. Guardians can view linked children on web and Flutter, with restricted guardian linking and revocation on web; identity email verification is not proof of custody. Staff can manage admission cases and enroll approved students on web. Pipeline configuration uses a permission-gated immutable builder. Public applications and document intake remain unavailable. Transfers, academic rollover, file storage, email, payments, push notifications, secure offline sync, reporting and operational integrations are not enabled. Mobile sign-in is debug-only pending verified HTTPS callbacks, device integration tests and release signing.

Use synthetic data only. Do not import real school records or publish production services while release gates remain open.
