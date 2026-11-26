create table school_module_catalog (
    module_key varchar(40) primary key,
    default_enabled boolean not null
);
insert into school_module_catalog values ('attendance',true),('exams',true);
grant select on school_module_catalog to edu_app;
alter table school_module_setting drop constraint school_module_setting_module_key_check;
alter table school_module_setting add constraint school_module_catalog_key
    foreign key(module_key) references school_module_catalog(module_key);

insert into permission_catalog(permission,group_name,label,delegable) values
    ('exams.read','Examinations','View school examination sessions',true),
    ('exams.manage','Examinations','Manage and publish examination sessions',true);
do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
        cross join permission_catalog p
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('exams.read','exams.manage')
        on conflict do nothing;
    end loop;
end $$;

create table exam_session (
    school_id uuid not null,
    year_id uuid not null,
    term_id uuid not null,
    class_id uuid not null,
    subject_id uuid not null,
    id uuid not null,
    title varchar(140) not null,
    exam_on date not null,
    starts_minute smallint not null check(starts_minute between 0 and 1439),
    ends_minute smallint not null check(ends_minute between 1 and 1439 and ends_minute>starts_minute),
    room varchar(100),
    room_key varchar(100),
    state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','CANCELLED')),
    revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    primary key(school_id,id),
    foreign key(school_id,year_id,term_id) references academic_term(school_id,year_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id),
    check((room is null)=(room_key is null))
);
create index exam_session_by_day on exam_session(school_id,exam_on,state,starts_minute);
alter table exam_session enable row level security;
alter table exam_session force row level security;
create policy school_exam_access on exam_session for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on exam_session to edu_app;
grant update(state,revision) on exam_session to edu_app;
