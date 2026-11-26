# Initial threat model

| Risk | Current control | Remaining validation |
| --- | --- | --- |
| Cross-school record access | Authenticated subject and school-scoped permission checks plus forced PostgreSQL RLS | Exercise dual-tenant live sessions, all new objects and workers |
| Privilege escalation via role name or header | Tenant roles resolve through permission joins; caller-supplied school ID alone confers nothing | Grant management and resource-scope tests |
| Accidental disclosure of minors’ data | Minimal student projection, authenticated directory, public model separated | Field scopes, retention, export controls and deletion workflows |
| Token theft | API accepts only valid audience-bound bearer tokens; application logs do not include tokens | Secure mobile storage, web session rotation, revocation, MFA |
| Duplicate or unsafe registration | Tenant-local uniqueness, validation and transaction | Idempotency keys for offline writes and imports |

No production assurance is claimed before live integration, consent/privacy and operational gates pass.
