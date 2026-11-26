alter table fee_invoice drop constraint fee_invoice_state_check;
alter table fee_invoice add column revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    add column issued_at timestamptz,
    add constraint fee_invoice_lifecycle check(
        (state='DRAFT' and issued_at is null) or (state='ISSUED' and issued_at is not null));
grant update(state,revision,issued_at) on fee_invoice to edu_app;
create index fee_invoice_by_student on fee_invoice(school_id,student_id,id) where state='ISSUED';
