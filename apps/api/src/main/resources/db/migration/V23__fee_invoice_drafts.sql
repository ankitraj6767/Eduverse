alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure',
        'admissions.intake','admissions.transition','admissions.decide','admissions.enroll','admissions.documents.manage',
        'fees.read','fees.manage','fees.issue'));

create table fee_invoice (
    school_id uuid not null,
    id uuid not null,
    plan_id uuid not null,
    student_id uuid not null,
    reference varchar(40) not null,
    currency char(3) not null check(currency ~ '^[A-Z]{3}$'),
    state varchar(12) not null default 'DRAFT' check(state='DRAFT'),
    created_at timestamptz not null default now(),
    primary key(school_id,id),
    unique(school_id,plan_id,student_id),
    unique(school_id,reference),
    foreign key(school_id,plan_id) references fee_plan(school_id,id),
    foreign key(school_id,student_id) references student(school_id,id)
);
create table fee_invoice_line (
    school_id uuid not null,
    invoice_id uuid not null,
    position smallint not null check(position between 1 and 20),
    label varchar(100) not null,
    amount_minor bigint not null check(amount_minor between 1 and 10000000000),
    due_on date not null,
    primary key(school_id,invoice_id,position),
    foreign key(school_id,invoice_id) references fee_invoice(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['fee_invoice','fee_invoice_line'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_fee_invoice_data on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
