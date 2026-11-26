# Security status

The initial API is bearer-only with no ambient cookie authentication. School membership and permission are checked server-side for every student request. Tenant context is transaction-local; PostgreSQL forces RLS, and the non-owner runtime role cannot bypass it. Student creation and its audit record commit in the same transaction. The app identity cannot read, update or delete audit records.

Compose is development-only and binds services to loopback. Never import real students into the development environment. Before release, establish encryption and secret rotation, production-specific database roles and ingress, MFA, resource/field scopes, guardian linkage checks, privacy and retention policies, rate limiting, backup/restore and audit monitoring. Integrations must default off until configured and tested.
