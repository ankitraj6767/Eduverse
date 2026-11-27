# Existing-school permission rollout proposal

**Design only.** This is neither a live grant workflow nor authorization to
change any school's access. Keep the existing role and module checks intact.

## What happens today

[School provisioning](../apps/api/src/main/java/com/eduverse/PlatformSchools.java)
copies the permission catalogue into a protected owner role when it creates an
unpublished school. A school created after a permission is added therefore has
that key configured for its future owner. It is not effective until the exact
verified owner invitation is redeemed and any feature module and other
permissions allow it. A school created before the catalogue addition retains
its earlier role definition, even if an unclaimed code is rotated or redeemed
afterwards. [Invitation redemption](../apps/api/src/main/java/com/eduverse/SchoolInvitations.java)
assigns the role already recorded for that invite; it does not refresh the
catalogue. An established owner cannot obtain another bootstrap role by
rotating a code.

A catalogue-only migration does not grant existing roles the new key.
[Role administration](../apps/api/src/main/java/com/eduverse/SchoolRoles.java)
can delegate only effective permissions already held, and does not edit or
assign protected ownership. [Module settings](../apps/api/src/main/java/com/eduverse/SchoolModules.java)
do not grant permissions. An older school with no holder needs a separately
approved operational grant; switching on a module or saving an ordinary role
cannot create its first grant.

## Proposed one-school pilot

1. A functioning school administrator stages an **empty, dedicated custom
   role** assigned to one verified active member in that school. No feature
   permission is added while staging. Review the exact school, one
   release-approved delegable key, intended recipient, role revision, and
   current module state and revision. A general catalogue flag is not an
   eligibility list for this operation.
2. Obtain explicit school-owner consent for those exact facts. Verify the
   signed current actor is the active redeemed subject of that school's
   non-revoked bootstrap owner invitation and still holds the exact protected
   role referenced by it. A role label, pending or revoked invite, email
   address alone, ordinary administrator, or platform operator is not proof
   of consent. If the school lacks a functioning administrator or that owner
   provenance, stop for a separate ownership and approval review.
3. An independently authorized operator reviews the same scope. Any future
   procedure must recheck the exact consent revision, dedicated role revision,
   active school and recipient, sole role assignment (including inactive
   assignments), catalogue allowlist and module state at application. Append
   one permission to that role, with a new role revision and one audit event,
   or make no change. Exact replay must not create another grant or audit;
   expired/mismatched consent or stale state requires a new review. Do not
   change the protected owner role, memberships, other tenants or module
   settings. The operator gains no school membership or feature access.

Dormancy is not automatic. The new `placement_lifecycle` module starts off;
its permission does not enable it or supply the required academic and student
permissions. A school may already have `website` enabled for its homepage:
attaching `website.pages.draft` then takes effect immediately. Leave a proposal
unapplied until the school explicitly accepts that effect. Do not pause an
existing website to stage a grant. A future self-service claim would need the
same exact school consent, an independently approved grant allowlist and a
separate staged application boundary. It is not an owner bypass.

## Release gates

Record the approval and grant provenance for the exact school, role, key and
operator, with an access-controlled record of the intended recipient. Do not
create an identity lookup or expose subjects, email addresses, invite codes
or broader role holdings in results or public logs. Removing the exact
permission later requires a fresh review and minimal audit; it does not undo
separate grants already delegated through the ordinary role system.

Prove on two disposable schools: old-role and pending-invite upgrade cases;
new provisioning and verified redemption with module off; owner, actor,
recipient, role and tenant mismatch; stale consent/revision and concurrent
role changes; rejection when a second assignee exists; idempotent replay and
exact removal. Verify one authorized audit and unchanged other roles, access,
history and module settings, including a website that was already on.
Follow the [deployment](DEPLOYMENT.md) and [release](RELEASE_GATES.md) gates.
No automatic backfill, production grant, new runtime endpoint or deployment
is proposed here.
