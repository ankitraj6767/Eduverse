-- The provisioning service is disabled unless an operator is allowlisted and has the privileged
-- issuer role. This policy limits SQL writes to the newly allocated school in that transaction.
create policy platform_school_insert on school for insert with check
    (id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and id = nullif(current_setting('eduverse.platform_school_id',true),'')::uuid
     and active and not public_enabled and brand_revision=0);
grant insert(id,slug,display_name,brand_color,timezone,locale) on school to edu_app;

create policy platform_permission_bootstrap on role_permission for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and school_id = nullif(current_setting('eduverse.platform_school_id',true),'')::uuid
     and role_id = nullif(current_setting('eduverse.platform_owner_role',true),'')::uuid
     and not exists (select 1 from school_membership where school_membership.school_id=role_permission.school_id));

alter table school_member_invite add column bootstrap_owner_role_id uuid,
    add column redeemed_subject varchar(255),
    add constraint bootstrap_invite_role foreign key(school_id,bootstrap_owner_role_id) references school_role(school_id,id),
    add constraint invitation_kind_exclusive check (bootstrap_owner_role_id is null or guardian_student_id is null);
create unique index school_initial_owner_invitation on school_member_invite(school_id) where bootstrap_owner_role_id is not null;
grant update(redeemed_subject) on school_member_invite to edu_app;

create policy bootstrap_owner_grant on membership_role for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid
     and subject = current_setting('eduverse.enrollment_subject',true)
     and exists (select 1 from school_member_invite i where i.school_id=membership_role.school_id
        and i.id=nullif(current_setting('eduverse.enrollment_invite_id',true),'')::uuid
        and i.bootstrap_owner_role_id=membership_role.role_id and i.redeemed_at is not null
        and i.redeemed_subject=membership_role.subject and i.revoked_at is null));
