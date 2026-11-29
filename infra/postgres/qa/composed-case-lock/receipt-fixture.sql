-- Held only; one synthetic test DB/one case mode per invocation.
-- The fixed object/blob/attribution below is intentionally inert. It is NOT a
-- verified application download, real human action, cryptographic issuer or grant.
\set ON_ERROR_STOP on
\set VERBOSITY terse
begin;
set local search_path=pg_catalog,public;
create schema held_review_atomic;
revoke all on schema held_review_atomic from public,edu_app;
create table held_review_atomic.claim(
  mode text not null check(mode in ('replay','rollback','stale','expiry')),
  witness uuid primary key, request_ref uuid not null, completion uuid not null,
  authority_ref uuid not null, receipt uuid not null, generation bigint not null,
  completed timestamptz not null, expires timestamptz not null,
  check(request_ref<>completion and generation=1 and completed<expires)
);
create table held_review_atomic.consumption(
  school uuid not null, case_id uuid not null, requirement uuid not null,
  generation bigint not null, receipt uuid primary key, request_ref uuid not null, completion uuid not null,
  unique(school,case_id,requirement,generation),
  unique(school,request_ref), unique(school,completion)
);
create table held_review_atomic.review_audit(
  receipt uuid primary key references held_review_atomic.consumption(receipt),
  outcome text not null check(outcome='VERIFIED')
);
create table held_review_atomic.baseline(value jsonb not null);
create function held_review_atomic.snapshot() returns jsonb language sql stable security invoker
set search_path=pg_catalog as $snap$
 select jsonb_build_array(
  (select jsonb_agg(to_jsonb(s) order by id) from public.school s),
  (select jsonb_agg(to_jsonb(m) order by school_id,subject) from public.school_membership m),
  (select jsonb_agg(to_jsonb(c) order by school_id,id) from public.admission_case c),
  (select jsonb_agg(to_jsonb(h) order by school_id,case_id,revision) from public.admission_case_history h),
  (select jsonb_agg(to_jsonb(a) order by id) from public.audit_event a),
  (select jsonb_agg(to_jsonb(d) order by school_id,id) from public.admission_document d),
  (select jsonb_agg(to_jsonb(b) order by school_id,document_id) from public.admission_document_blob b),
  (select jsonb_agg(to_jsonb(v) order by school_id,document_id,event_id) from public.admission_document_verdict v),
  (select jsonb_agg(to_jsonb(a) order by school_id,id) from public.admission_review_officer_authority a),
  (select count(*) from public.admission_enrollment))
$snap$;

-- Use the exact qualified predecessor fixture and one explicit strict native request expiry.
create temporary table held_mode on commit drop as select :'case_mode'::text mode;
do $setup$
declare
  v_school constant uuid:='ec000000-0000-4000-8000-000000000001';
  v_pipeline constant uuid:='ec000000-0000-4000-8000-000000000002';
  v_case constant uuid:='ec000000-0000-4000-8000-000000000003';
  v_form constant uuid:='ec000000-0000-4000-8000-000000000004';
  v_req constant uuid:='ec000000-0000-4000-8000-000000000005';
  v_doc constant uuid:='ec000000-0000-4000-8000-000000000007';
  v_request constant uuid:='ec000000-0000-4000-8001-000000000003';
  v_authority constant uuid:='ec000000-0000-4000-8001-000000000004';
  v_clock timestamptz:=clock_timestamp();
  v_mode text;
begin
  select mode into strict v_mode from pg_temp.held_mode;
  if current_database()<>'eduverse_admission_case_qa' or current_user<>'edu_migrate' or session_user<>'edu_migrate'
     or current_setting('server_version_num')::int<>170012
     or (select count(*) from public.school)<>2 or (select count(*) from public.admission_case)<>1
     or (select count(*) from public.admission_document)<>2 or exists(select from public.audit_event)
     or exists(select from public.admission_review_slot_head)
     or exists(select from public.admission_review_delivery_witness)
     or exists(select from public.admission_review_human_receipt)
     or exists(select from public.admission_review_officer_authority)
     or exists(select from public.admission_enrollment) then
     raise exception 'Unexpected disposable fixture state';
  end if;
  insert into public.school_membership(school_id,subject) values(v_school,'inert-fixture-officer');
  insert into public.admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage,occurred_at)
    values(v_school,v_case,1,'inert-fixture-opener',null,'review',v_clock-interval '5 seconds');
  update public.admission_document set state='CLEAN'
    where (school_id,case_id,id)=(v_school,v_case,v_doc);
  insert into public.admission_document_blob(school_id,document_id,object_version,media_type,nonce,ciphertext)
    values(v_school,v_doc,'Inert Version A','image/png',decode(repeat('00',12),'hex'),decode(repeat('00',17),'hex'));
  insert into public.admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict,created_at,scanner_subject)
    values(v_school,v_doc,'qa.atomic.synthetic.clean','Inert Version A',repeat('a',64),'CLEAN',v_clock-interval '2 seconds','inert-fixture-scanner');
  insert into public.audit_event(id,school_id,actor_subject,action,resource_id,occurred_at) values
    ('ec000000-0000-4000-8001-000000000001',v_school,'inert-fixture-uploader','admissions.document.encrypted-bytes-bound',v_doc,v_clock-interval '3 seconds'),
    ('ec000000-0000-4000-8001-000000000002',v_school,'inert-fixture-scanner','admissions.document.clean',v_doc,v_clock-interval '2 seconds'),
    (v_request,v_school,'inert-fixture-officer','admissions.document.clean-download-requested',v_doc,v_clock-interval '1 second');
  insert into public.admission_review_slot_head
    select doc.school_id,doc.case_id,v_pipeline,1,v_req,1,doc.id,
      sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
        doc.school_id,doc.case_id,doc.id,doc.object_version,doc.sha256)::text,'UTF8'))
    from public.admission_document doc where (doc.school_id,doc.case_id,doc.id)=(v_school,v_case,v_doc);
  insert into public.admission_review_officer_authority(school_id,id,case_id,case_revision,pipeline_id,form_id,
       choice_revision,checklist_version,requirement_id,officer_subject,valid_from,expires_at)
    values(v_school,v_authority,v_case,1,v_pipeline,v_form,1,1,v_req,'inert-fixture-officer',
       v_clock-interval '4 seconds',v_clock+interval '5 minutes');
  insert into held_review_atomic.claim values(v_mode,
    'ec000000-0000-4000-8001-000000000005',v_request,'ec000000-0000-4000-8001-000000000006',v_authority,
    'ec000000-0000-4000-8001-000000000007',1,v_clock,
    v_clock+case when v_mode='expiry' then interval '20 seconds' else interval '3 minutes' end);
  insert into held_review_atomic.baseline values(held_review_atomic.snapshot());
end
$setup$;
-- Do not create or call the earlier slot-first consume_once helper.
revoke all on all tables in schema held_review_atomic from public,edu_app;
revoke all on all functions in schema held_review_atomic from public,edu_app;
commit;
select 'held_atomic_fixture_ready';
