insert into school_module_catalog values ('curriculum_objectives',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('curriculum_objectives.read','Curriculum objectives','Read private published objectives for an exact configured catalog tuple',true),
 ('curriculum_objectives.draft','Curriculum objectives','Draft ordered plain-text objectives for an exact configured catalog tuple',true),
 ('curriculum_objectives.publish','Curriculum objectives','Review and publish or withdraw exact private curriculum objective snapshots',true);

-- Validation of the JSON shape, length and order; the service also normalizes and checks plain text.
create function valid_curriculum_objective_list(value jsonb) returns boolean language plpgsql immutable as $$
declare item jsonb; text_item text;
begin
    if jsonb_typeof(value)<>'array' then return false; end if;
    if jsonb_array_length(value) not between 1 and 12 then return false; end if;
    for item in select x from jsonb_array_elements(value) items(x) loop
        if jsonb_typeof(item)<>'string' then return false; end if;
        text_item=item #>> '{}';
        if char_length(text_item) not between 1 and 240 or btrim(text_item)='' or text_item ~ '[[:cntrl:]]' then
            return false;
        end if;
    end loop;
    return true;
end $$;

create table school_objective_snapshot (
    school_id uuid not null,
    year_id uuid not null,
    term_id uuid not null,
    class_id uuid not null,
    subject_id uuid not null,
    id uuid not null,
    author_subject varchar(255) not null,
    objectives jsonb not null check(valid_curriculum_objective_list(objectives)),
    primary key(school_id,year_id,term_id,class_id,subject_id,id),
    foreign key(school_id,year_id,term_id) references academic_term(school_id,year_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id),
    foreign key(school_id,author_subject) references school_membership(school_id,subject)
);
create table school_objective_pointer (
    school_id uuid not null,
    year_id uuid not null,
    term_id uuid not null,
    class_id uuid not null,
    subject_id uuid not null,
    draft_id uuid not null,
    published_id uuid,
    revision bigint not null check(revision between 1 and 9007199254740991),
    primary key(school_id,year_id,term_id,class_id,subject_id),
    foreign key(school_id,year_id,term_id,class_id,subject_id,draft_id)
        references school_objective_snapshot(school_id,year_id,term_id,class_id,subject_id,id),
    foreign key(school_id,year_id,term_id,class_id,subject_id,published_id)
        references school_objective_snapshot(school_id,year_id,term_id,class_id,subject_id,id)
);
create function guard_curriculum_objective_pointer() returns trigger language plpgsql as $$
begin
    if tg_op='INSERT' then
        if new.revision<>1 or new.published_id is not null then
            raise exception 'An objective pointer must begin as a private draft' using errcode='23514';
        end if;
    elsif new.revision<>old.revision+1
        or (new.draft_id is distinct from old.draft_id) = (new.published_id is distinct from old.published_id)
        or (new.published_id is not null and new.published_id is distinct from old.published_id and new.published_id<>new.draft_id)
    then
        raise exception 'Objective pointer transition must change exactly one current scope' using errcode='23514';
    end if;
    return new;
end $$;
create trigger curriculum_objective_pointer_guard before insert or update on school_objective_pointer
    for each row execute function guard_curriculum_objective_pointer();

do $$
declare table_name text;
begin
    foreach table_name in array array['school_objective_snapshot','school_objective_pointer'] loop
        execute format('alter table %I enable row level security',table_name);
        execute format('alter table %I force row level security',table_name);
        execute format('create policy exact_curriculum_objectives_school on %I using (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',table_name);
        execute format('grant select on %I to edu_app',table_name);
    end loop;
end $$;
grant insert on school_objective_snapshot to edu_app;
grant insert(school_id,year_id,term_id,class_id,subject_id,draft_id,revision) on school_objective_pointer to edu_app;
grant update(draft_id,published_id,revision) on school_objective_pointer to edu_app;
