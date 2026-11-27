insert into school_module_catalog values ('staff_time',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('staff_time.self','Private staff time','Record and read this staff account’s own school-day check-in and check-out',true);

-- One immutable in, then at most one immutable out. Idempotency is scoped to the exact school/account.
create table school_staff_time_punch (
    school_id uuid not null,
    staff_subject varchar(255) not null,
    school_day date not null,
    day_id uuid not null,
    timezone varchar(64) not null,
    action varchar(9) not null check(action in ('CHECK_IN','CHECK_OUT')),
    operation_id uuid not null,
    occurred_at timestamptz not null,
    required_action varchar(9) generated always as
        (case when action='CHECK_OUT' then 'CHECK_IN' else null end) stored,
    primary key(school_id,staff_subject,school_day,action),
    unique(school_id,staff_subject,operation_id),
    unique(school_id,staff_subject,school_day,action,day_id,timezone),
    foreign key(school_id,staff_subject) references school_membership(school_id,subject),
    foreign key(school_id,staff_subject,school_day,required_action,day_id,timezone)
        references school_staff_time_punch(school_id,staff_subject,school_day,action,day_id,timezone),
    check((occurred_at at time zone timezone)::date=school_day)
);
create unique index staff_time_day_opaque_id on school_staff_time_punch(school_id,day_id) where action='CHECK_IN';
alter table school_staff_time_punch enable row level security;
alter table school_staff_time_punch force row level security;
create policy exact_own_staff_time on school_staff_time_punch
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and staff_subject=nullif(current_setting('eduverse.staff_time_actor',true),''))
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and staff_subject=nullif(current_setting('eduverse.staff_time_actor',true),''));
grant select,insert on school_staff_time_punch to edu_app;
