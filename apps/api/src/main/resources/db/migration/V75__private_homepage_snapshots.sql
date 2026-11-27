insert into school_module_catalog(module_key,default_enabled) values('website',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('website.homepage.draft','School website','Draft structured plain-text school homepage blocks',true),
 ('website.homepage.publish','School website','Review and publish or withdraw exact homepage snapshots',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
      ('website.homepage.draft','website.homepage.publish')
    on conflict do nothing;
 end loop;
end $$;
create function valid_school_homepage_blocks(value jsonb) returns boolean language plpgsql immutable as $$
declare block jsonb; item jsonb; kind text; seen text[]:=array[]::text[];
begin
 if jsonb_typeof(value)<>'array' then return false; end if;
 if jsonb_array_length(value)>3 then return false; end if;
 for block in select v from jsonb_array_elements(value) parts(v) loop
   if jsonb_typeof(block)<>'object' or not (block ?& array['kind','heading'])
     or jsonb_typeof(block->'kind')<>'string' or jsonb_typeof(block->'heading')<>'string'
     or char_length(block->>'heading') not between 1 and 100 then return false; end if;
   kind:=block->>'kind';
   if kind=any(seen) then return false; end if;
   seen:=array_append(seen,kind);
   if kind in ('ABOUT','ADMISSIONS') then
     if not (block ? 'body') or block-array['kind','heading','body']<>'{}'::jsonb
        or jsonb_typeof(block->'body')<>'string' or char_length(block->>'body') not between 1 and 600 then return false; end if;
   elsif kind='FAQ' then
     if not (block ? 'entries') or block-array['kind','heading','entries']<>'{}'::jsonb
        or jsonb_typeof(block->'entries')<>'array' then return false; end if;
     if jsonb_array_length(block->'entries') not between 1 and 6 then return false; end if;
     for item in select v from jsonb_array_elements(block->'entries') entries(v) loop
       if jsonb_typeof(item)<>'object' or not (item ?& array['question','answer'])
         or item-array['question','answer']<>'{}'::jsonb or jsonb_typeof(item->'question')<>'string'
         or jsonb_typeof(item->'answer')<>'string' or char_length(item->>'question') not between 1 and 120
         or char_length(item->>'answer') not between 1 and 400 then return false; end if;
     end loop;
   else return false; end if;
 end loop;
 return true;
end $$;
create table school_homepage_snapshot (
 school_id uuid not null references school(id),
 id uuid not null,
 author_subject varchar(255) not null,
 blocks jsonb not null check(valid_school_homepage_blocks(blocks)),
 primary key(school_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject)
);
create table school_homepage_pointer (
 school_id uuid primary key references school(id),
 draft_id uuid not null,
 published_id uuid,
 revision bigint not null check(revision between 1 and 9007199254740991),
 foreign key(school_id,draft_id) references school_homepage_snapshot(school_id,id),
 foreign key(school_id,published_id) references school_homepage_snapshot(school_id,id)
);
create function guard_school_homepage_pointer() returns trigger language plpgsql as $$
begin
 if new.revision<>old.revision+1 or new.school_id<>old.school_id or
    (new.draft_id is distinct from old.draft_id and new.published_id is distinct from old.published_id)
    or (new.published_id is not null and new.published_id is distinct from old.published_id and new.published_id<>new.draft_id) then
   raise exception 'Invalid school homepage pointer transition' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_school_homepage_pointer before update on school_homepage_pointer
 for each row execute function guard_school_homepage_pointer();
alter table school_homepage_snapshot enable row level security;
alter table school_homepage_snapshot force row level security;
alter table school_homepage_pointer enable row level security;
alter table school_homepage_pointer force row level security;
create policy school_homepage_snapshot_tenant on school_homepage_snapshot
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy school_homepage_pointer_tenant on school_homepage_pointer
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_homepage_snapshot to edu_app;
grant select on school_homepage_pointer to edu_app;
grant insert(school_id,draft_id,revision) on school_homepage_pointer to edu_app;
grant update(draft_id,published_id,revision) on school_homepage_pointer to edu_app;
