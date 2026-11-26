# Architecture

Start as a Spring Boot modular monolith with PostgreSQL as the business source of truth. Keycloak authenticates people; it does not grant business permissions. A JWT subject identifies the caller only after issuer, audience, signature and expiry validation by the API. SQL grants come from active memberships, tenant-owned roles and explicit permission keys. An administrator-facing role/configuration editor will be built separately; no API bypasses these checks.

The initial directory module uses JdbcClient so tenant context and all dependent reads and writes share the same database transaction. Database rows include school IDs and composite constraints; the non-owner runtime role cannot bypass forced row-level security. Future ORM modules must preserve those invariants. The public branding endpoint returns only deliberately public fields and does not share a student lookup path.

One Next.js web workspace and one Flutter mobile codebase consume the versioned OpenAPI contract. Use BFF sessions on the web and authorization-code PKCE on mobile. Keep business rules, authorization and audit authoritative on the server.
