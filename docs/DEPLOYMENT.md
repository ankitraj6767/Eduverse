# Deployment

Local infrastructure is for development only. Do not deploy it as-is.

Release gates: complete applicable end-to-end scenarios on web, supported Android and iOS; prove tenant/resource isolation and auditability; approve data retention and incident procedures; run backup/restore and rollback rehearsals; set up real OIDC and TLS with managed secrets; test provider integrations with sandbox credentials; then confirm hosting destination and any costs. No production data, publication or live payment is implied by local smoke tests.

The owner asked for deployment once the complete product is verified, not during incremental construction.
