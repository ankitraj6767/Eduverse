-- Private metadata only. No existing role holder/backfill, module enable, school value
-- or platform bootstrap change. The existing future-owner catalogue copy is unchanged;
-- that literal grant alone cannot access the default-off independent module.
insert into school_module_catalog(module_key,default_enabled) values ('institution_profile',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('schools.profile.configure','School administration','Configure private institution profile metadata',true);

-- Append-only version chain. No metadata is inferred from school name, country,
-- branding, module, curriculum catalogue or operational policy.
create table school_institution_profile (
    school_id uuid not null references school(id),
    id uuid not null check(id<>'00000000-0000-0000-0000-000000000000'::uuid),
    revision bigint not null check(revision between 1 and 9007199254740991),
    predecessor_revision bigint,
    institution_category varchar(32) check(institution_category in
        ('PRESCHOOL','PRIMARY','SECONDARY','HIGHER_SECONDARY','K12','INTERNATIONAL',
         'RESIDENTIAL','BOARDING','COACHING_TRAINING','OTHER')),
    curriculum_framework varchar(32) check(curriculum_framework in
        ('CBSE','ICSE','STATE_BOARD','IB','CAMBRIDGE','CUSTOM_INTERNATIONAL',
         'ACTIVITY_BASED','COMPETENCY_BASED','INSTITUTION_DEFINED','OTHER')),
    recorded_by varchar(255) not null check(btrim(recorded_by)<>''),
    recorded_at timestamptz not null default clock_timestamp() check(isfinite(recorded_at)),
    primary key(school_id,revision),
    unique(school_id,id),
    foreign key(school_id,recorded_by) references school_membership(school_id,subject),
    foreign key(school_id,predecessor_revision) references school_institution_profile(school_id,revision),
    check((revision=1 and predecessor_revision is null) or
          (revision>1 and predecessor_revision is not null and predecessor_revision=revision-1)),
    check((institution_category is null)=(curriculum_framework is null))
);
alter table school_institution_profile enable row level security;
alter table school_institution_profile force row level security;
create policy institution_profile_read on school_institution_profile for select
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy institution_profile_append on school_institution_profile for insert
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
revoke all on school_institution_profile from public,edu_app;
grant select,insert on school_institution_profile to edu_app;

create function reject_institution_profile_mutation() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
    raise exception 'Institution profile revision history is append-only' using errcode='55000';
end $$;
create trigger institution_profile_append_only before update or delete or truncate on school_institution_profile
    for each statement execute function reject_institution_profile_mutation();
revoke all on function reject_institution_profile_mutation() from public,edu_app;
