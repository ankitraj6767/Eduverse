insert into school_module_catalog values ('lesson_plans',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('lesson_plans.read','Dated lesson plans','Read private dated plans for exact configured timetable occurrences',true),
 ('lesson_plans.draft','Dated lesson plans','Draft and read exact plans for configured timetable occurrences using academic access',true),
 ('lesson_plans.assigned','Dated lesson plans','Read and draft plans only for your exact current base teacher assignment',true);

create function valid_lesson_plan_activities(value jsonb) returns boolean language plpgsql immutable as $$
declare item jsonb; text_item text;
begin
    if jsonb_typeof(value)<>'array' then return false; end if;
    if jsonb_array_length(value) not between 1 and 8 then return false; end if;
    for item in select x from jsonb_array_elements(value) items(x) loop
        if jsonb_typeof(item)<>'string' then return false; end if;
        text_item=item #>> '{}';
        if char_length(text_item) not between 1 and 240 or btrim(text_item)='' or text_item ~ '[[:cntrl:]]' then
            return false;
        end if;
    end loop;
    return true;
end $$;

create table school_lesson_plan_snapshot (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    term_id uuid not null,
    period_id uuid not null,
    lesson_on date not null,
    revision bigint not null check(revision between 1 and 9007199254740991),
    id uuid not null,
    author_subject varchar(255) not null,
    planned_timezone varchar(64) not null,
    planned_on date not null,
    observed_at timestamptz not null,
    starts_at timestamptz not null,
    ends_at timestamptz not null,
    objective varchar(240) not null check(btrim(objective)<>'' and objective !~ '[[:cntrl:]]'),
    activities jsonb not null check(valid_lesson_plan_activities(activities)),
    wrap_up varchar(240) check(wrap_up is null or (btrim(wrap_up)<>'' and wrap_up !~ '[[:cntrl:]]')),
    primary key(school_id,year_id,class_id,term_id,period_id,lesson_on,revision),
    unique(school_id,year_id,class_id,term_id,period_id,lesson_on,revision,id),
    unique(school_id,id),
    foreign key(school_id,year_id,class_id,term_id,period_id)
        references class_timetable_period(school_id,year_id,class_id,term_id,id),
    foreign key(school_id,author_subject) references school_membership(school_id,subject),
    check(planned_on between lesson_on-30 and lesson_on),
    check(observed_at<starts_at and starts_at<ends_at),
    check((observed_at at time zone planned_timezone)::date=planned_on),
    check((starts_at at time zone planned_timezone)::date=lesson_on and (ends_at at time zone planned_timezone)::date=lesson_on)
);
create table school_lesson_plan_pointer (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    term_id uuid not null,
    period_id uuid not null,
    lesson_on date not null,
    revision bigint not null check(revision between 1 and 9007199254740991),
    snapshot_id uuid not null,
    primary key(school_id,year_id,class_id,term_id,period_id,lesson_on),
    foreign key(school_id,year_id,class_id,term_id,period_id,lesson_on,revision,snapshot_id)
        references school_lesson_plan_snapshot(school_id,year_id,class_id,term_id,period_id,lesson_on,revision,id)
);
create function guard_lesson_plan_pointer() returns trigger language plpgsql as $$
begin
    if tg_op='INSERT' then
        if new.revision<>1 then
            raise exception 'Dated lesson plan must begin at its first revision' using errcode='23514';
        end if;
    elsif new.revision<>old.revision+1 or new.snapshot_id=old.snapshot_id then
        raise exception 'Dated lesson plan can only advance to a new snapshot' using errcode='23514';
    end if;
    return new;
end $$;
create trigger lesson_plan_pointer_guard before insert or update on school_lesson_plan_pointer
    for each row execute function guard_lesson_plan_pointer();

do $$
declare table_name text;
begin
    foreach table_name in array array['school_lesson_plan_snapshot','school_lesson_plan_pointer'] loop
        execute format('alter table %I enable row level security',table_name);
        execute format('alter table %I force row level security',table_name);
        execute format('create policy exact_lesson_plan_school on %I using (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',table_name);
        execute format('grant select,insert on %I to edu_app',table_name);
    end loop;
end $$;
grant update(revision,snapshot_id) on school_lesson_plan_pointer to edu_app;
