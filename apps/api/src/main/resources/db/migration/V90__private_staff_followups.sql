insert into school_module_catalog(module_key,default_enabled) values ('staff_followups',false);
insert into permission_catalog(permission,group_name,label,delegable)
 values ('staff_followups.own','Private staff follow-ups','Keep your own dated operational follow-ups',true);

create table school_staff_followup (
    school_id uuid not null,
    id uuid not null,
    staff_subject varchar(255) not null,
    operation_id uuid not null,
    kind varchar(30) not null check(kind in ('CHECK_SHARED_EQUIPMENT','PREPARE_SHARED_MATERIALS','REVIEW_ROOM_SETUP',
        'REVIEW_SUPPLY_LEVEL','CHECK_RESOURCE_RETURN')),
    priority varchar(6) not null check(priority in ('NORMAL','HIGH')),
    due_on date not null,
    created_school_day date not null,
    timezone varchar(64) not null,
    state varchar(9) not null default 'OPEN',
    revision bigint not null default 1,
    primary key(school_id,id),
    unique(school_id,staff_subject,operation_id),
    foreign key(school_id,staff_subject) references school_membership(school_id,subject),
    check(due_on between created_school_day and created_school_day + 90),
    check((state='OPEN' and revision=1) or (state in ('COMPLETED','DISMISSED') and revision=2))
);
create index own_staff_followup_due_page on school_staff_followup(school_id,staff_subject,due_on,id);
create index own_staff_followup_state_due_page on school_staff_followup(school_id,staff_subject,state,due_on,id);
alter table school_staff_followup enable row level security;
alter table school_staff_followup force row level security;
create policy own_staff_followup_exact on school_staff_followup
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and staff_subject=nullif(current_setting('eduverse.staff_followup_actor',true),''))
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and staff_subject=nullif(current_setting('eduverse.staff_followup_actor',true),''));

create function enforce_staff_followup_lifecycle() returns trigger language plpgsql as $$
begin
    if TG_OP='INSERT' and new.state='OPEN' and new.revision=1 then return new; end if;
    if TG_OP='UPDATE' and old.state='OPEN' and old.revision=1
        and new.state in ('COMPLETED','DISMISSED') and new.revision=2 then return new; end if;
    raise exception 'Invalid staff follow-up lifecycle' using errcode='23514';
end $$;
create trigger staff_followup_lifecycle before insert or update on school_staff_followup
    for each row execute function enforce_staff_followup_lifecycle();
grant select,insert on school_staff_followup to edu_app;
grant update(state,revision) on school_staff_followup to edu_app;
