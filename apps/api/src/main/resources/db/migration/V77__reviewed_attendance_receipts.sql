insert into school_module_catalog(module_key,default_enabled) values('attendance_reviewed_batches',false);

-- Durable, append-only idempotency receipt. No roster, individual marks, or staff-visible actor output.
create table reviewed_attendance_receipt (
    school_id uuid not null,
    actor_subject varchar(255) not null,
    operation_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    session_date date not null,
    review_digest varchar(64) not null check (review_digest ~ '^[0-9a-f]{64}$'),
    applied_count smallint not null check (applied_count between 1 and 50),
    primary key (school_id,actor_subject,operation_id),
    foreign key (school_id,year_id,class_id) references academic_class(school_id,year_id,id)
);
alter table reviewed_attendance_receipt enable row level security;
alter table reviewed_attendance_receipt force row level security;
create policy reviewed_attendance_receipt_scope on reviewed_attendance_receipt
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and actor_subject=nullif(current_setting('eduverse.attendance_receipt_actor',true),''))
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid
        and actor_subject=nullif(current_setting('eduverse.attendance_receipt_actor',true),''));
grant select,insert on reviewed_attendance_receipt to edu_app;
