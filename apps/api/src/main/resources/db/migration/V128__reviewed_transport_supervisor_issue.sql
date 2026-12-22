-- Separate durable receipt for an explicitly reviewed supervisor issuance.
-- Legacy grant rows are not backfilled. The application may append and read
-- exact operation evidence, never update or delete it.
create table transport_supervisor_issue_operation (
    school_id uuid not null,
    operation_id uuid not null check(operation_id<>'00000000-0000-0000-0000-000000000000'::uuid),
    route_id uuid not null,
    grant_id uuid not null,
    issuer_subject varchar(255) not null,
    expected_route_revision bigint not null check(expected_route_revision between 0 and 9007199254740991),
    primary key(school_id,operation_id),
    unique(school_id,route_id,grant_id),
    foreign key(school_id,route_id,grant_id) references transport_supervisor_grant(school_id,route_id,id),
    foreign key(school_id,issuer_subject) references school_membership(school_id,subject)
);
alter table transport_supervisor_issue_operation enable row level security;
alter table transport_supervisor_issue_operation force row level security;
create policy reviewed_transport_issue_tenant on transport_supervisor_issue_operation
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
revoke all on transport_supervisor_issue_operation from public,edu_app;
grant select,insert on transport_supervisor_issue_operation to edu_app;

-- Only reviewed grants gain this additional terminal revocation boundary.
-- Existing exact revoke can still close them; unlinked legacy rows keep V51
-- behavior. This invoker trigger uses the existing tenant RLS and table ACL,
-- not a new privileged execution path.
create function transport_keep_reviewed_supervisor_revocation()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $guard$
begin
    if old.revoked_at is not null and new.revoked_at is distinct from old.revoked_at and
        exists(select 1 from public.transport_supervisor_issue_operation o
            where (o.school_id,o.route_id,o.grant_id)=(old.school_id,old.route_id,old.id)) then
        raise exception 'Reviewed supervisor revocation is terminal' using errcode='23514';
    end if;
    return new;
end
$guard$;
create trigger transport_reviewed_supervisor_revocation
before update of revoked_at on transport_supervisor_grant
for each row execute function transport_keep_reviewed_supervisor_revocation();

-- App ACL remains append-only for operation evidence and grants are not
-- widened to table update/delete or a new catalog permission.
do $guard$
begin
    if has_table_privilege('edu_app','public.transport_supervisor_issue_operation','UPDATE,DELETE,TRUNCATE')
        or has_any_column_privilege('edu_app','public.transport_supervisor_issue_operation','UPDATE') then
        raise exception 'Reviewed transport operation evidence must be append-only';
    end if;
end
$guard$;
