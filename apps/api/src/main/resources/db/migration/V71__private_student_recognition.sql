insert into school_module_catalog(module_key,default_enabled) values('recognition',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('recognition.records.read','Student recognition','Read exact positive recognition records',true),
 ('recognition.draft','Student recognition','Submit a positive recognition draft for exact current placement',true),
 ('recognition.review','Student recognition','Independently approve or decline positive recognition drafts',true),
 ('recognition.publish','Student recognition','Release reviewed recognition privately or withdraw it',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
      ('recognition.records.read','recognition.draft','recognition.review','recognition.publish')
    on conflict do nothing;
 end loop;
end $$;
create table school_student_honour (
 school_id uuid not null,
 student_id uuid not null,
 id uuid not null,
 academic_year_id uuid not null,
 class_id uuid not null,
 title varchar(100) not null check(length(trim(title))>0),
 kind varchar(20) not null check(kind in ('ACADEMIC','SPORT','ARTS','SERVICE','TEAMWORK','OTHER_POSITIVE')),
 academic_year_label varchar(100) not null,
 class_label varchar(100) not null,
 section varchar(80) not null,
 recorded_on date not null,
 author_subject varchar(255) not null,
 reviewer_subject varchar(255),
 publisher_subject varchar(255),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','APPROVED','DECLINED','RELEASED','WITHDRAWN')),
 revision bigint not null default 0,
 released_at timestamptz,
 released_on date,
 withdrawn_at timestamptz,
 primary key(school_id,student_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,academic_year_id,class_id) references academic_class(school_id,year_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject),
 foreign key(school_id,reviewer_subject) references school_membership(school_id,subject),
 foreign key(school_id,publisher_subject) references school_membership(school_id,subject),
 check(reviewer_subject is null or reviewer_subject<>author_subject),
 check(publisher_subject is null or (publisher_subject<>author_subject and publisher_subject<>reviewer_subject)),
 check((state='DRAFT' and revision=0 and reviewer_subject is null and publisher_subject is null) or
       (state in ('APPROVED','DECLINED') and revision=1 and reviewer_subject is not null and publisher_subject is null) or
       (state='RELEASED' and revision=2 and reviewer_subject is not null and publisher_subject is not null) or
       (state='WITHDRAWN' and revision=3 and reviewer_subject is not null and publisher_subject is not null)),
 check((state in ('RELEASED','WITHDRAWN'))=(released_at is not null and released_on is not null)),
 check((released_at is null)=(released_on is null)),
 check((state='WITHDRAWN')=(withdrawn_at is not null))
);
create index student_honour_released_exact on school_student_honour(school_id,student_id,id) where state='RELEASED';
alter table school_student_honour enable row level security;
alter table school_student_honour force row level security;
create policy school_student_honour_tenant on school_student_honour
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school_student_honour to edu_app;
grant insert(school_id,student_id,id,academic_year_id,class_id,title,kind,academic_year_label,class_label,section,recorded_on,author_subject)
 on school_student_honour to edu_app;
grant update(reviewer_subject,publisher_subject,state,revision,released_at,released_on,withdrawn_at) on school_student_honour to edu_app;
create function guard_student_honour_lifecycle() returns trigger language plpgsql as $$
begin
 if (to_jsonb(new)-array['reviewer_subject','publisher_subject','state','revision','released_at','released_on','withdrawn_at'])
        is distinct from (to_jsonb(old)-array['reviewer_subject','publisher_subject','state','revision','released_at','released_on','withdrawn_at'])
    or new.revision<>old.revision+1 or not (
    (old.state='DRAFT' and new.state in ('APPROVED','DECLINED')) or
    (old.state='APPROVED' and new.state='RELEASED') or
    (old.state='RELEASED' and new.state='WITHDRAWN')) or
    (old.state<>'DRAFT' and new.reviewer_subject is distinct from old.reviewer_subject) or
    (old.state='RELEASED' and (new.publisher_subject is distinct from old.publisher_subject
       or new.released_at is distinct from old.released_at or new.released_on is distinct from old.released_on)) then
   raise exception 'Student recognition lifecycle is immutable' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_student_honour_lifecycle before update on school_student_honour
 for each row execute function guard_student_honour_lifecycle();
