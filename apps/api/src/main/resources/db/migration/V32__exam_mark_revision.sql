insert into permission_catalog(permission,group_name,label,delegable) values
 ('exams.marks.enter','Examinations','Enter marks for authorized classes',true),
 ('exams.marks.approve','Examinations','Approve a reviewed marks revision',true),
 ('exams.marks.publish','Examinations','Release or withdraw approved marks',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
    cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
        ('exams.marks.enter','exams.marks.approve','exams.marks.publish')
    on conflict do nothing;
 end loop;
end $$;
alter table exam_session add constraint exam_session_placement_identity unique(school_id,id,year_id,class_id);

create table exam_mark_policy (
 school_id uuid not null,
 exam_id uuid not null,
 maximum_points numeric(8,2) not null check(maximum_points>0),
 primary key(school_id,exam_id),
 foreign key(school_id,exam_id) references exam_session(school_id,id)
);
create table exam_mark (
 school_id uuid not null,
 exam_id uuid not null,
 year_id uuid not null,
 class_id uuid not null,
 student_id uuid not null,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 current_version bigint,
 approved_version bigint,
 released_version bigint,
 primary key(school_id,exam_id,student_id),
 foreign key(school_id,exam_id,year_id,class_id) references exam_session(school_id,id,year_id,class_id),
 foreign key(school_id,year_id,student_id,class_id) references student_placement(school_id,year_id,student_id,class_id),
 foreign key(school_id,exam_id) references exam_mark_policy(school_id,exam_id),
 check(approved_version is null or approved_version=current_version),
 check(released_version is null or released_version<=current_version)
);
create table exam_mark_version (
 school_id uuid not null,
 exam_id uuid not null,
 student_id uuid not null,
 version bigint not null check(version between 1 and 9007199254740991),
 mark_status varchar(8) not null check(mark_status in ('SCORED','ABSENT','EXEMPT')),
 points numeric(8,2),
 recorded_at timestamptz not null default now(),
 primary key(school_id,exam_id,student_id,version),
 foreign key(school_id,exam_id,student_id) references exam_mark(school_id,exam_id,student_id),
 check((points is not null)=(mark_status='SCORED')),
 check(points>=0)
);
alter table exam_mark
 add constraint current_mark_version foreign key(school_id,exam_id,student_id,current_version) references exam_mark_version,
 add constraint approved_mark_version foreign key(school_id,exam_id,student_id,approved_version) references exam_mark_version,
 add constraint released_mark_version foreign key(school_id,exam_id,student_id,released_version) references exam_mark_version;
do $$
declare entity text;
begin
 foreach entity in array array['exam_mark_policy','exam_mark','exam_mark_version'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy exam_mark_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on exam_mark_policy,exam_mark,exam_mark_version to edu_app;
grant update(revision,current_version,approved_version,released_version) on exam_mark to edu_app;
