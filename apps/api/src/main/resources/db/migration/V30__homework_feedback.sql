insert into permission_catalog(permission,group_name,label,delegable)
values('academics.submissions.grade','Academics','Score and release homework feedback',true);
do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,'academics.submissions.grade' from school_member_invite i
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null on conflict do nothing;
    end loop;
end $$;

create table homework_feedback (
    school_id uuid not null,
    homework_id uuid not null,
    student_id uuid not null,
    submission_revision bigint not null check(submission_revision>=1),
    score integer not null check(score>=0),
    max_score integer not null check(max_score between 1 and 1000),
    comment varchar(2000) not null,
    published boolean not null default false,
    revision bigint not null default 1 check(revision between 1 and 9007199254740991),
    graded_at timestamptz not null default now(),
    primary key(school_id,homework_id,student_id),
    foreign key(school_id,homework_id,student_id)
        references homework_submission(school_id,homework_id,student_id),
    check(score<=max_score)
);
alter table homework_feedback enable row level security;
alter table homework_feedback force row level security;
create policy school_homework_feedback on homework_feedback for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on homework_feedback to edu_app;
grant update(score,max_score,comment,submission_revision,published,revision,graded_at) on homework_feedback to edu_app;
