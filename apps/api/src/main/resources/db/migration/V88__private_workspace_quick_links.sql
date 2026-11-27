insert into school_module_catalog values ('workspace_quick_links',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('workspace_quick_links.read','Workspace quick links','See approved pins for this staff account’s available tools',true),
 ('workspace_quick_links.configure','Workspace quick links','Arrange the school’s closed list of workspace tool pins',true);
create function valid_workspace_quick_links(value jsonb) returns boolean language plpgsql immutable as $$
declare item jsonb; code text; seen text[]:=array[]::text[];
begin
    if jsonb_typeof(value)<>'array' then return false; end if;
    if jsonb_array_length(value)>4 then return false; end if;
    for item in select v from jsonb_array_elements(value) elements(v) loop
        if jsonb_typeof(item)<>'string' then return false; end if;
        code=item #>> '{}';
        if code not in ('ACADEMIC_SETUP','CURRICULUM','EXAM_CALENDAR','SCHOOL_CALENDAR') or code=any(seen) then
            return false;
        end if;
        seen=array_append(seen,code);
    end loop;
    return true;
end $$;
create table school_workspace_quick_links (
    school_id uuid primary key references school(id),
    links jsonb not null check(valid_workspace_quick_links(links)),
    revision bigint not null check(revision between 1 and 9007199254740991)
);
alter table school_workspace_quick_links enable row level security;
alter table school_workspace_quick_links force row level security;
create policy workspace_quick_links_school on school_workspace_quick_links
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_workspace_quick_links to edu_app;
grant update(links,revision) on school_workspace_quick_links to edu_app;
