insert into school_module_catalog(module_key,default_enabled) values('library_reservations',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('library_reservations.staff.read','Library','Read exact school library reservation queues',true),
 ('library_reservations.staff.manage','Library','Cancel reviewed school library reservations',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null
      and p.permission in ('library_reservations.staff.read','library_reservations.staff.manage')
    on conflict do nothing;
 end loop;
end $$;
alter table library_loan add constraint library_loan_reservation_scope unique(school_id,book_id,student_id,id);
create table library_reservation (
 school_id uuid not null,
 book_id uuid not null,
 id uuid not null,
 student_id uuid not null,
 actor_subject varchar(255) not null,
 linked_at timestamptz not null,
 operation_id uuid not null,
 ordinal bigint not null check(ordinal between 1 and 9007199254740991),
 requested_at timestamptz not null,
 expires_at timestamptz not null check(expires_at>requested_at),
 expires_on date not null,
 state varchar(12) not null default 'WAITING' check(state in ('WAITING','CANCELLED','FULFILLED','EXPIRED')),
 revision bigint not null default 0,
 fulfilled_loan_id uuid,
 primary key(school_id,book_id,id),
 unique(school_id,book_id,ordinal),
 unique(school_id,book_id,operation_id),
 foreign key(school_id,book_id) references library_book(school_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,actor_subject) references school_membership(school_id,subject),
 foreign key(school_id,book_id,student_id,fulfilled_loan_id) references library_loan(school_id,book_id,student_id,id),
 check((state='WAITING' and revision=0) or (state<>'WAITING' and revision=1)),
 check((state='FULFILLED')=(fulfilled_loan_id is not null))
);
create unique index library_reservation_once_fulfilled on library_reservation(school_id,fulfilled_loan_id) where fulfilled_loan_id is not null;
create unique index library_reservation_one_pending on library_reservation(school_id,book_id,student_id) where state='WAITING';
create index library_reservation_queue on library_reservation(school_id,book_id,ordinal) where state='WAITING';
create index library_reservation_member on library_reservation(school_id,student_id,id);
alter table library_reservation enable row level security;
alter table library_reservation force row level security;
create policy library_reservation_tenant on library_reservation
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on library_reservation to edu_app;
grant update(state,revision,fulfilled_loan_id) on library_reservation to edu_app;
