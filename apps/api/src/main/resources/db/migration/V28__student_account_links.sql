insert into permission_catalog(permission,group_name,label,delegable)
values('students.accounts.manage','Students and families','Manage verified student account access',true);
do $$
declare tenant uuid;
begin
    for tenant in select id from school loop
        perform set_config('eduverse.school_id',tenant::text,true);
        insert into role_permission(school_id,role_id,permission)
        select distinct tenant,i.bootstrap_owner_role_id,'students.accounts.manage' from school_member_invite i
        where i.school_id=tenant and i.bootstrap_owner_role_id is not null on conflict do nothing;
    end loop;
end $$;
alter table school_member_invite add column student_account_student_id uuid,
    add constraint student_account_invite_relation foreign key(school_id,student_account_student_id) references student(school_id,id);
alter table school_member_invite drop constraint invitation_kind_exclusive;
alter table school_member_invite add constraint invitation_kind_exclusive
    check(num_nonnulls(bootstrap_owner_role_id,guardian_student_id,student_account_student_id)<=1);

create table student_account (
    school_id uuid not null,
    student_id uuid not null,
    subject varchar(255) not null,
    linked_at timestamptz not null default now(),
    revoked_at timestamptz,
    primary key(school_id,student_id),
    unique(school_id,subject),
    foreign key(school_id,student_id) references student(school_id,id),
    foreign key(school_id,subject) references school_membership(school_id,subject)
);
alter table student_account enable row level security;
alter table student_account force row level security;
create policy school_student_account on student_account for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on student_account to edu_app;
grant update(revoked_at) on student_account to edu_app;
