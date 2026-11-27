-- New exact private page only, using the existing default-off website module.
-- No automatic grants, homepage migration, public pointer or publication state.
insert into permission_catalog(permission,group_name,label,delegable) values
 ('website.pages.draft','School website','Draft the private Academic Programs page',true);

create function valid_school_academic_programs_draft(doc jsonb) returns boolean language plpgsql immutable as $$
declare block jsonb; item jsonb; kind text; seen text[]:=array[]::text[]; titles text[]; label text;
begin
 if jsonb_typeof(doc)<>'object' or not(doc ?& array['title','blocks']) or doc-array['title','blocks']<>'{}'::jsonb
    or jsonb_typeof(doc->'title')<>'string' or char_length(doc->>'title') not between 1 and 100
    or jsonb_typeof(doc->'blocks')<>'array' then return false; end if;
 if jsonb_array_length(doc->'blocks') not between 1 and 3 then return false; end if;
 for block in select part from jsonb_array_elements(doc->'blocks') b(part) loop
   if jsonb_typeof(block)<>'object' or not(block ?& array['kind','heading'])
      or jsonb_typeof(block->'kind')<>'string' or jsonb_typeof(block->'heading')<>'string'
      or char_length(block->>'heading') not between 1 and 100 then return false; end if;
   kind:=block->>'kind';
   if kind=any(seen) then return false; end if;
   seen:=array_append(seen,kind);
   if kind in ('OVERVIEW','LEARNING_APPROACH') then
     if not(block ? 'body') or block-array['kind','heading','body']<>'{}'::jsonb
        or jsonb_typeof(block->'body')<>'string' or char_length(block->>'body') not between 1 and 480
        then return false; end if;
   elsif kind='PROGRAMS' then
     if not(block ? 'items') or block-array['kind','heading','items']<>'{}'::jsonb
        or jsonb_typeof(block->'items')<>'array' then return false; end if;
     if jsonb_array_length(block->'items') not between 1 and 6 then return false; end if;
     titles:=array[]::text[];
     for item in select part from jsonb_array_elements(block->'items') i(part) loop
       if jsonb_typeof(item)<>'object' or not(item ?& array['title','summary'])
          or item-array['title','summary']<>'{}'::jsonb
          or jsonb_typeof(item->'title')<>'string' or char_length(item->>'title') not between 1 and 100
          or jsonb_typeof(item->'summary')<>'string' or char_length(item->>'summary') not between 1 and 250
          then return false; end if;
       label:=item->>'title';
       -- The stricter Unicode/URL policy and normalized case uniqueness live in the bounded API parser.
       if label=any(titles) then return false; end if;
       titles:=array_append(titles,label);
     end loop;
   else return false;
   end if;
 end loop;
 return 'PROGRAMS'=any(seen);
end $$;

create table school_academic_programs_draft (
 school_id uuid not null references school(id),
 revision bigint not null check(revision between 1 and 9007199254740991),
 id uuid not null,
 author_subject varchar(255) not null,
 document jsonb not null check(octet_length(document::text)<=24576 and valid_school_academic_programs_draft(document)),
 primary key(school_id,revision),
 unique(school_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject)
);
alter table school_academic_programs_draft enable row level security;
alter table school_academic_programs_draft force row level security;
create policy school_academic_programs_draft_tenant on school_academic_programs_draft
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_academic_programs_draft to edu_app;
