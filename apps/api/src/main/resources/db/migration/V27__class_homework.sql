insert into permission_catalog(permission,group_name,label,delegable) values
    ('academics.assignments.read','Academics','View class homework',true),
    ('academics.assignments.manage','Academics','Create and publish class homework',true);

do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,p.permission
        from school_member_invite i cross join permission_catalog p
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
          ('academics.assignments.read','academics.assignments.manage')
        on conflict do nothing;
    end loop;
end $$;

create table class_homework (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    term_id uuid not null,
    subject_id uuid not null,
    id uuid not null,
    title varchar(140) not null,
    instructions varchar(4000) not null,
    due_on date not null,
    published boolean not null default false,
    revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    primary key(school_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key(school_id,year_id,term_id) references academic_term(school_id,year_id,id),
    foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id)
);
create index class_homework_by_class on class_homework(school_id,class_id,id);
alter table class_homework enable row level security;
alter table class_homework force row level security;
create policy school_homework_access on class_homework for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on class_homework to edu_app;
grant update(published,revision) on class_homework to edu_app;
