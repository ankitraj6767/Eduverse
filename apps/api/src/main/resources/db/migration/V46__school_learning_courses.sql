insert into school_module_catalog(module_key,default_enabled) values('learning',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('learning.courses.read','Learning','Read courses in authorized classes',true),
 ('learning.courses.manage','Learning','Author and publish courses in authorized classes',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('learning.courses.read','learning.courses.manage')
    on conflict do nothing;
 end loop;
end $$;
create table learning_course (
 school_id uuid not null,
 year_id uuid not null,
 class_id uuid not null,
 subject_id uuid not null,
 id uuid not null,
 title varchar(140) not null check(length(trim(title))>0),
 summary varchar(1200) not null check(length(trim(summary))>0),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','ARCHIVED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 created_at timestamptz not null default now(),
 published_at timestamptz,
 primary key(school_id,id),
 unique(school_id,year_id,class_id,id),
 foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
 foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id),
 check((state='DRAFT')=(published_at is null))
);
create index learning_course_class_page on learning_course(school_id,year_id,class_id,id);
create table learning_lesson (
 school_id uuid not null,
 course_id uuid not null,
 id uuid not null,
 position integer not null check(position between 1 and 200),
 title varchar(140) not null check(length(trim(title))>0),
 body varchar(18000) not null check(length(trim(body))>0),
 primary key(school_id,course_id,id),
 unique(school_id,course_id,position),
 foreign key(school_id,course_id) references learning_course(school_id,id)
);
do $$
declare entity text;
begin
 foreach entity in array array['learning_course','learning_lesson'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy learning_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on learning_course,learning_lesson to edu_app;
grant update(title,summary,state,revision,published_at) on learning_course to edu_app;
grant update(title,body) on learning_lesson to edu_app;
