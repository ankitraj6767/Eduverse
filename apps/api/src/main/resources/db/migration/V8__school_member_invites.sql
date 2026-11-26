create table school_member_invite (
    school_id uuid not null references school(id),
    id uuid not null,
    email varchar(254) not null,
    token_hash varchar(64) not null check (token_hash ~ '^[0-9a-f]{64}$'),
    expires_at timestamptz not null default (now() + interval '24 hours'),
    redeemed_at timestamptz,
    revoked_at timestamptz,
    check (redeemed_at is null or revoked_at is null),
    primary key(school_id,id),
    unique (school_id,token_hash)
);
alter table school_member_invite enable row level security;
alter table school_member_invite force row level security;
create policy member_invite_access on school_member_invite for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_member_invite to edu_app;
grant update(redeemed_at,revoked_at) on school_member_invite to edu_app;

alter table school_membership enable row level security;
alter table school_membership force row level security;
create policy school_member_resolution on school_membership for select using (true);
create policy school_member_enrollment on school_membership for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and subject = current_setting('eduverse.enrollment_subject',true)
     and active);
grant insert(school_id,subject,active) on school_membership to edu_app;
