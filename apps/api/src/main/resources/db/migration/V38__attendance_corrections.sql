insert into permission_catalog(permission,group_name,label,delegable) values
 ('attendance.corrections.request','Attendance','Request a correction to recorded class attendance',true),
 ('attendance.corrections.decide','Attendance','Approve or reject scoped attendance corrections',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
    cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
        ('attendance.corrections.request','attendance.corrections.decide')
    on conflict do nothing;
 end loop;
end $$;
create table attendance_correction (
 school_id uuid not null,
 year_id uuid not null,
 class_id uuid not null,
 session_date date not null,
 student_id uuid not null,
 id uuid not null,
 original_status varchar(16) not null check(original_status in ('PRESENT','ABSENT','LATE','EXCUSED')),
 requested_status varchar(16) not null check(requested_status in ('PRESENT','ABSENT','LATE','EXCUSED')),
 original_revision bigint not null check(original_revision between 1 and 9007199254740990),
 reason varchar(400) not null,
 request_subject varchar(255) not null,
 created_at timestamptz not null default now(),
 state varchar(12) not null default 'PENDING' check(state in ('PENDING','APPROVED','REJECTED')),
 revision bigint not null default 0 check(revision between 0 and 1),
 decision_subject varchar(255),
 decision_reason varchar(400),
 decided_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,year_id,class_id,session_date,student_id)
  references class_attendance(school_id,year_id,class_id,session_date,student_id),
 check(original_status<>requested_status),
 check(num_nonnulls(decision_subject,decision_reason,decided_at)=case when state='PENDING' then 0 else 3 end),
 check(decision_subject is null or decision_subject<>request_subject)
);
create index attendance_correction_scoped_list on attendance_correction(school_id,year_id,class_id,session_date,id);
create unique index attendance_single_open_correction
 on attendance_correction(school_id,year_id,class_id,session_date,student_id) where state='PENDING';
alter table attendance_correction enable row level security;
alter table attendance_correction force row level security;
create policy correction_tenant on attendance_correction
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on attendance_correction to edu_app;
grant update(state,revision,decision_subject,decision_reason,decided_at) on attendance_correction to edu_app;
