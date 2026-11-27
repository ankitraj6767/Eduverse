insert into school_module_catalog(module_key,default_enabled) values('timetable_substitutions',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('timetable_substitutions.read','Timetable substitutions','Read exact private teacher substitution records',true),
 ('timetable_substitutions.draft','Timetable substitutions','Propose a substitute for one exact occurrence',true),
 ('timetable_substitutions.publish','Timetable substitutions','Review and assign exact teacher substitutions',true),
 ('timetable_substitutions.cover','Timetable substitutions','Opt into coverage for existing assigned classes',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
      ('timetable_substitutions.read','timetable_substitutions.draft','timetable_substitutions.publish')
    on conflict do nothing;
 end loop;
end $$;

create table school_timetable_cover_profile (
 school_id uuid not null,
 id uuid not null,
 teacher_subject varchar(255) not null,
 label varchar(100) not null check(length(trim(label))>0),
 enabled boolean not null,
 primary key(school_id,id),
 unique(school_id,teacher_subject),
 foreign key(school_id,teacher_subject) references school_membership(school_id,subject)
);
alter table class_timetable_period add constraint timetable_substitution_scope unique(school_id,year_id,class_id,term_id,id);
create table school_teacher_substitution (
 school_id uuid not null,
 year_id uuid not null,
 class_id uuid not null,
 term_id uuid not null,
 period_id uuid not null,
 id uuid not null,
 cover_on date not null,
 timezone varchar(64) not null,
 starts_at timestamptz not null,
 ends_at timestamptz not null check(ends_at>starts_at),
 profile_id uuid not null,
 cover_label varchar(100) not null,
 author_subject varchar(255) not null,
 publisher_subject varchar(255),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','ASSIGNED','CANCELLED')),
 revision bigint not null default 0,
 primary key(school_id,id),
 foreign key(school_id,year_id,class_id,term_id,period_id) references class_timetable_period(school_id,year_id,class_id,term_id,id),
 foreign key(school_id,profile_id) references school_timetable_cover_profile(school_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject),
 foreign key(school_id,publisher_subject) references school_membership(school_id,subject),
 check(publisher_subject is null or publisher_subject<>author_subject),
 check((state='DRAFT' and revision=0 and publisher_subject is null) or
       (state='ASSIGNED' and revision=1 and publisher_subject is not null) or
       (state='CANCELLED' and ((revision=1 and publisher_subject is null) or (revision=2 and publisher_subject is not null))))
);
create unique index timetable_one_active_substitution on school_teacher_substitution(school_id,period_id,cover_on) where state<>'CANCELLED';
create index timetable_substitute_active_teacher on school_teacher_substitution(school_id,profile_id,cover_on) where state='ASSIGNED';
create index timetable_substitution_exact_period on school_teacher_substitution(school_id,period_id,cover_on,id);
create function guard_teacher_substitution_lifecycle() returns trigger language plpgsql as $$
begin
 if (to_jsonb(new)-array['state','revision','publisher_subject'])
    is distinct from (to_jsonb(old)-array['state','revision','publisher_subject'])
    or new.revision<>old.revision+1
    or not ((old.state='DRAFT' and new.state in ('ASSIGNED','CANCELLED'))
        or (old.state='ASSIGNED' and new.state='CANCELLED'))
    or (new.state='CANCELLED' and new.publisher_subject is distinct from old.publisher_subject) then
   raise exception 'Teacher substitution record is immutable' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_teacher_substitution_lifecycle before update on school_teacher_substitution
 for each row execute function guard_teacher_substitution_lifecycle();
alter table school_timetable_cover_profile enable row level security;
alter table school_timetable_cover_profile force row level security;
alter table school_teacher_substitution enable row level security;
alter table school_teacher_substitution force row level security;
create policy school_timetable_cover_profile_tenant on school_timetable_cover_profile
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy school_teacher_substitution_tenant on school_teacher_substitution
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_timetable_cover_profile to edu_app;
grant update(label,enabled) on school_timetable_cover_profile to edu_app;
grant select on school_teacher_substitution to edu_app;
grant insert(school_id,year_id,class_id,term_id,period_id,id,cover_on,timezone,starts_at,ends_at,profile_id,cover_label,author_subject)
 on school_teacher_substitution to edu_app;
grant update(state,revision,publisher_subject) on school_teacher_substitution to edu_app;
