insert into permission_catalog(permission,group_name,label,delegable)
values('academics.submissions.read','Academics','Review submitted homework',true);
do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,'academics.submissions.read' from school_member_invite i
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null on conflict do nothing;
    end loop;
end $$;
create table homework_submission (
    school_id uuid not null,
    homework_id uuid not null,
    student_id uuid not null,
    answer varchar(4000) not null,
    revision bigint not null default 1 check(revision between 1 and 9007199254740991),
    submitted_at timestamptz not null default now(),
    primary key(school_id,homework_id,student_id),
    foreign key(school_id,homework_id) references class_homework(school_id,id),
    foreign key(school_id,student_id) references student_account(school_id,student_id)
);
alter table homework_submission enable row level security;
alter table homework_submission force row level security;
create policy school_homework_submission on homework_submission for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on homework_submission to edu_app;
grant update(answer,revision,submitted_at) on homework_submission to edu_app;
