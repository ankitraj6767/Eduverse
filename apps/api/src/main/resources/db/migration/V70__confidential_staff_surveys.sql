insert into school_module_catalog(module_key,default_enabled) values('surveys',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('surveys.manage','Staff surveys','Author and publish private staff surveys',true),
 ('surveys.respond','Staff surveys','Participate in published staff surveys',true),
 ('surveys.results.read','Staff surveys','Read thresholded results of closed staff surveys',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
      ('surveys.manage','surveys.respond','surveys.results.read')
    on conflict do nothing;
 end loop;
end $$;

create function valid_staff_survey_def(shape jsonb) returns boolean language plpgsql immutable as $$
declare prompt jsonb; option jsonb;
begin
 if jsonb_typeof(shape)<>'array' or jsonb_array_length(shape) not between 1 and 8 then return false; end if;
 for prompt in select value from jsonb_array_elements(shape) loop
   if jsonb_typeof(prompt)<>'object' or not (prompt ?& array['prompt','choices'])
      or prompt-'prompt'-'choices'<>'{}'::jsonb or jsonb_typeof(prompt->'prompt')<>'string'
      or char_length(btrim(prompt->>'prompt')) not between 1 and 200
      or jsonb_typeof(prompt->'choices')<>'array' then return false; end if;
   if jsonb_array_length(prompt->'choices') not between 2 and 5 then return false; end if;
   for option in select value from jsonb_array_elements(prompt->'choices') loop
     if jsonb_typeof(option)<>'string' or char_length(btrim(option #>> '{}')) not between 1 and 80 then return false; end if;
   end loop;
 end loop;
 return true;
end $$;

create table school_staff_survey (
 school_id uuid not null references school(id),
 id uuid not null,
 title varchar(120) not null check(length(trim(title))>0),
 definition jsonb not null check(valid_staff_survey_def(definition)),
 state varchar(8) not null default 'DRAFT' check(state in ('DRAFT','OPEN','CLOSED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id)
);
create index school_staff_survey_open on school_staff_survey(school_id,id) where state='OPEN';
create function guard_staff_survey_snapshot() returns trigger language plpgsql as $$
begin
 if new.revision<>old.revision+1 or
    (old.state='DRAFT' and new.state not in ('DRAFT','OPEN')) or
    (old.state='OPEN' and new.state<>'CLOSED') or old.state='CLOSED' or
    ((old.state<>'DRAFT' or new.state<>'DRAFT') and (new.definition<>old.definition or new.title<>old.title)) then
   raise exception 'Staff survey publication or revision is immutable' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_staff_survey_snapshot before update on school_staff_survey for each row execute function guard_staff_survey_snapshot();

create table school_staff_survey_ballot (
 school_id uuid not null,
 survey_id uuid not null,
 respondent_subject varchar(255) not null,
 operation_id uuid not null,
 -- Positions are immutable and validated under the locked published survey.
 picks jsonb not null check(jsonb_typeof(picks)='array' and jsonb_array_length(picks) between 1 and 8),
 -- No public ballot ID, response timestamp, or audit entry.
 primary key(school_id,survey_id,respondent_subject),
 foreign key(school_id,survey_id) references school_staff_survey(school_id,id),
 foreign key(school_id,respondent_subject) references school_membership(school_id,subject)
);
alter table school_staff_survey enable row level security;
alter table school_staff_survey force row level security;
alter table school_staff_survey_ballot enable row level security;
alter table school_staff_survey_ballot force row level security;
create policy staff_survey_tenant on school_staff_survey
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy staff_ballot_tenant on school_staff_survey_ballot
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school_staff_survey,school_staff_survey_ballot to edu_app;
grant insert(school_id,id,title,definition) on school_staff_survey to edu_app;
grant update(title,definition,state,revision) on school_staff_survey to edu_app;
grant insert on school_staff_survey_ballot to edu_app;
create function guard_staff_survey_ballot() returns trigger language plpgsql as $$
declare snapshot jsonb;
begin
 select definition into snapshot from school_staff_survey
  where school_id=new.school_id and id=new.survey_id and state='OPEN' for share;
 if not found or jsonb_array_length(snapshot)<>jsonb_array_length(new.picks) then
   raise exception 'Staff ballot does not match an open survey' using errcode='23514';
 end if;
 if exists (select 1 from jsonb_array_elements(new.picks) with ordinality as pick(item,seq)
    where case when jsonb_typeof(pick.item)<>'number' or pick.item::text !~ '^[0-4]$' then true
      else pick.item::text::integer>=jsonb_array_length(snapshot->(pick.seq::integer-1)->'choices') end) then
   raise exception 'Staff ballot choice outside frozen question' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_staff_survey_ballot before insert on school_staff_survey_ballot
 for each row execute function guard_staff_survey_ballot();
