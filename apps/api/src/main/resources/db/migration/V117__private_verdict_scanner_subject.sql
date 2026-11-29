-- Attribute only fresh callback verdicts. Old rows deliberately keep NULL.
alter table admission_document_verdict add column scanner_subject varchar(255);

-- V20 grants table-wide select. Preserve precisely the original readable
-- columns, not the scanner subject. The existing insert and RLS stay unchanged.
revoke select on admission_document_verdict from edu_app;
grant select(school_id,document_id,event_id,object_version,sha256,verdict,created_at)
    on admission_document_verdict to edu_app;

-- Fail closed if a target environment inherits broader privileges.
do $$
begin
    if has_column_privilege('edu_app','admission_document_verdict','scanner_subject','SELECT')
        or has_column_privilege('edu_app','admission_document_verdict','scanner_subject','UPDATE') then
        raise exception 'Scanner attribution must not be readable or editable by edu_app';
    end if;
end $$;
