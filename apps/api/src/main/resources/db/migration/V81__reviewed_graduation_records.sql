insert into school_module_catalog values ('graduation',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('graduation.read','Reviewed graduation records','Read an exact known learner’s private dated graduation record',true),
 ('graduation.draft','Reviewed graduation records','Draft an exact reviewed placement’s dated graduation record',true),
 ('graduation.release','Reviewed graduation records','Release another author’s reviewed exact dated graduation record',true);

-- Historical documentation only. A foreign key proves exact placement without changing enrollment.
create table school_graduation_record (
    school_id uuid not null,
    student_id uuid not null,
    id uuid not null,
    academic_year_id uuid not null,
    class_id uuid not null,
    academic_year_label varchar(100) not null,
    class_label varchar(100) not null,
    section varchar(80) not null,
    drafted_on date not null,
    drafted_at timestamptz not null,
    drafted_timezone varchar(64) not null,
    author_subject varchar(255) not null,
    state varchar(9) not null default 'DRAFT' check(state in ('DRAFT','RELEASED','CANCELLED')),
    revision bigint not null default 1,
    released_on date,
    settled_at timestamptz,
    settled_timezone varchar(64),
    settled_by varchar(255),
    primary key(school_id,student_id,id),
    unique(school_id,id),
    foreign key(school_id,academic_year_id,student_id,class_id)
        references student_placement(school_id,year_id,student_id,class_id),
    check((drafted_at at time zone drafted_timezone)::date=drafted_on),
    check(
        (state='DRAFT' and revision=1 and released_on is null and settled_at is null
            and settled_timezone is null and settled_by is null)
        or
        (state='RELEASED' and revision=2 and released_on is not null and released_on>=drafted_on
            and settled_at is not null and settled_at>=drafted_at and settled_timezone is not null
            and settled_by is not null and settled_by<>author_subject
            and (settled_at at time zone settled_timezone)::date=released_on)
        or
        (state='CANCELLED' and revision=2 and released_on is null and settled_at is not null
            and settled_at>=drafted_at and settled_timezone is not null and settled_by is not null)
    )
);
create unique index one_current_graduation_record on school_graduation_record(school_id,student_id)
    where state in ('DRAFT','RELEASED');

-- The runtime column grants protect content; this also makes a terminal row immutable in the database.
create function enforce_graduation_transition() returns trigger language plpgsql as $$
begin
    if tg_op='INSERT' then
        if new.state<>'DRAFT' or new.revision<>1 then
            raise exception 'Graduation records begin in draft' using errcode='23514';
        end if;
    elsif old.state<>'DRAFT' or new.state not in ('RELEASED','CANCELLED') or new.revision<>old.revision+1 then
        raise exception 'Graduation record transition is terminal' using errcode='23514';
    end if;
    return new;
end $$;
create trigger graduation_transition before insert or update on school_graduation_record
    for each row execute function enforce_graduation_transition();

alter table school_graduation_record enable row level security;
alter table school_graduation_record force row level security;
create policy exact_graduation_school on school_graduation_record
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_graduation_record to edu_app;
grant update(state,revision,released_on,settled_at,settled_timezone,settled_by) on school_graduation_record to edu_app;
