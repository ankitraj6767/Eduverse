drop index school_initial_owner_invitation;
create unique index school_pending_owner_invitation on school_member_invite(school_id)
    where bootstrap_owner_role_id is not null and revoked_at is null and redeemed_at is null;
create unique index school_redeemed_owner_invitation on school_member_invite(school_id)
    where bootstrap_owner_role_id is not null and redeemed_at is not null;
