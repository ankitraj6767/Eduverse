insert into permission_catalog(permission,group_name,label,delegable) values
 ('library.loans.read','Library','View school circulation records',true),
 ('library.loans.manage','Library','Issue and return physical library copies',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('library.loans.read','library.loans.manage')
    on conflict do nothing;
 end loop;
end $$;
alter table library_copy add constraint library_copy_exact_edition unique(school_id,book_id,id);
create table library_loan (
 school_id uuid not null,
 id uuid not null,
 book_id uuid not null,
 copy_id uuid not null,
 student_id uuid not null,
 operation_id uuid not null,
 issued_on date not null,
 due_on date not null check(due_on>=issued_on),
 issued_at timestamptz not null default now(),
 returned_on date check(returned_on>=issued_on),
 returned_at timestamptz,
 primary key(school_id,id),
 unique(school_id,operation_id),
 foreign key(school_id,book_id,copy_id) references library_copy(school_id,book_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 check((returned_on is null)=(returned_at is null))
);
create unique index library_one_open_copy_loan on library_loan(school_id,copy_id) where returned_at is null;
create index library_loan_school_student on library_loan(school_id,student_id,id);
alter table library_loan enable row level security;
alter table library_loan force row level security;
create policy library_loans_tenant on library_loan
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on library_loan to edu_app;
grant update(returned_on,returned_at) on library_loan to edu_app;
