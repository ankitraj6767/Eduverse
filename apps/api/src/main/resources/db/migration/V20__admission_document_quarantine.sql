alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','students.guardians.manage',
        'schools.brand.configure','schools.roles.manage','schools.modules.manage','academics.read','academics.manage',
        'academics.class-staff.manage','attendance.read','attendance.manage','admissions.read','admissions.configure',
        'admissions.intake','admissions.transition','admissions.decide','admissions.enroll','admissions.documents.manage'));

create table admission_document (
    school_id uuid not null,
    case_id uuid not null,
    id uuid not null,
    label varchar(100) not null,
    object_key varchar(100) not null unique,
    object_version varchar(256),
    sha256 varchar(64) check(sha256 ~ '^[a-f0-9]{64}$'),
    size_bytes bigint check(size_bytes between 1 and 10485760),
    state varchar(16) not null default 'PENDING' check(state in ('PENDING','SCANNING','CLEAN','QUARANTINED')),
    check ((object_version is null)=(sha256 is null) and (sha256 is null)=(size_bytes is null)),
    check ((state='PENDING')=(object_version is null)),
    primary key(school_id,id),
    foreign key(school_id,case_id) references admission_case(school_id,id)
);
create index admission_document_by_case on admission_document(school_id,case_id,id);
create table admission_document_verdict (
    school_id uuid not null,
    document_id uuid not null,
    event_id varchar(128) not null,
    object_version varchar(256) not null,
    sha256 varchar(64) not null check(sha256 ~ '^[a-f0-9]{64}$'),
    verdict varchar(16) not null check(verdict in ('CLEAN','MALICIOUS','UNSUPPORTED','FAILED')),
    created_at timestamptz not null default now(),
    primary key(school_id,document_id,event_id),
    foreign key(school_id,document_id) references admission_document(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['admission_document','admission_document_verdict'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_documents on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
grant update(object_version,sha256,size_bytes,state) on admission_document to edu_app;
