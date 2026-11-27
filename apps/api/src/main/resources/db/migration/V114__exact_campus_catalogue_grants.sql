-- Separate opt-in. This changes no general membership authorization behavior
-- or existing campus, transport, academic or tenant-default rows.
insert into school_module_catalog(module_key,default_enabled) values ('campus_access',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('campus_access.assigned.read','Campuses','Read an exactly granted active campus catalogue entry',true),
 ('campus_access.grants.manage','Campuses','Issue and revoke exact campus catalogue grants',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission
    from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null
      and p.permission in ('campus_access.assigned.read','campus_access.grants.manage')
    on conflict do nothing;
 end loop;
end $$;

-- This is only read by campus catalogue grants. Historical stale generations
-- stay inert, even when no request observes the inactive membership.
-- NULL means the unrotated initial epoch. No historical membership rows
-- are rewritten or seeded; only future activity transitions create epochs.
alter table school_membership add column campus_access_generation uuid;
create function rotate_campus_access_generation() returns trigger language plpgsql as $$
begin
 new.campus_access_generation:=old.campus_access_generation;
 if old.active is distinct from new.active then
    new.campus_access_generation:=gen_random_uuid();
 end if;
 return new;
end $$;
create trigger school_membership_campus_access_generation before update on school_membership
 for each row execute function rotate_campus_access_generation();

create table school_campus_access_grant (
 school_id uuid not null,
 campus_id uuid not null,
 id uuid not null,
 subject varchar(255) not null,
 membership_generation uuid not null,
 revoked_at timestamptz,
 primary key(school_id,campus_id,id),
 foreign key(school_id,campus_id) references school_campus(school_id,id) on delete restrict,
 foreign key(school_id,subject) references school_membership(school_id,subject) on delete restrict
);
create unique index campus_access_one_live_member_generation
 on school_campus_access_grant(school_id,campus_id,subject,membership_generation) where revoked_at is null;
alter table school_campus_access_grant enable row level security;
alter table school_campus_access_grant force row level security;
create policy campus_access_school on school_campus_access_grant
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school_campus_access_grant to edu_app;
grant insert(school_id,campus_id,id,subject,membership_generation) on school_campus_access_grant to edu_app;
grant update(revoked_at) on school_campus_access_grant to edu_app;
create function enforce_campus_access_grant_revocation() returns trigger language plpgsql as $$
begin
 if old.revoked_at is not null or new.revoked_at is null
    or old.school_id<>new.school_id or old.campus_id<>new.campus_id or old.id<>new.id
    or old.subject<>new.subject or old.membership_generation<>new.membership_generation then
    raise exception 'Invalid campus grant revocation' using errcode='23514';
 end if;
 return new;
end $$;
create trigger campus_access_revocation_terminal before update on school_campus_access_grant
 for each row execute function enforce_campus_access_grant_revocation();
