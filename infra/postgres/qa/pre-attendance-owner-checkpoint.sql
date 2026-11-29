-- HELD, disposable fixture owner only. Never include in product or a default runner.
-- External statement inputs must come from independent synthetic cash evidence,
-- not the V42 receipt, known API reply or seeded control row being checked.
-- This deliberately does not authenticate that evidence, mint an actor or write a marker.
begin isolation level repeatable read read only;
set local search_path = pg_catalog;
with input as (
  select cast(:'case_id' as uuid) case_id, cast(:'learner' as uuid) learner,
    cast(:'invoice' as uuid) invoice, cast(:'payment' as uuid) payment,
    cast(:'operation' as uuid) operation, cast(:'recorder' as text) recorder,
    cast(:'statement_learner' as uuid) statement_learner,
    cast(:'statement_invoice' as uuid) statement_invoice,
    cast(:'statement_operation' as uuid) statement_operation,
    cast(:'statement_currency' as text) statement_currency,
    cast(:'statement_received_on' as date) statement_received_on,
    cast(:'statement_minor' as bigint) statement_minor
), lineage as (
  select a.school_id, i.id invoice, u.id learner, i.currency, i.issued_at, cfg.timezone
  from input x
  join public.admission_case a on a.id=x.case_id
    and a.school_id='ab100000-0000-4000-8000-000000000001'
  join public.school cfg on cfg.id=a.school_id and cfg.active
  join public.public_admission_submission s on (s.school_id,s.case_id)=(a.school_id,a.id)
  join public.qa_v101_actors g on g.actor='guardian' and g.subject=s.applicant_subject
  join public.admission_enrollment en on (en.school_id,en.case_id,en.student_id)=(a.school_id,a.id,x.learner)
  join public.student u on (u.school_id,u.id)=(en.school_id,en.student_id)
  join public.guardian_relationship gl on (gl.school_id,gl.student_id,gl.subject)=(u.school_id,u.id,g.subject)
  join public.school_membership m on (m.school_id,m.subject)=(gl.school_id,gl.subject)
  join public.student_placement pl on (pl.school_id,pl.student_id)=(u.school_id,u.id)
  join public.fee_plan f on (f.school_id,f.year_id,f.class_id)=(pl.school_id,pl.year_id,pl.class_id)
  join public.fee_invoice i on (i.school_id,i.plan_id,i.student_id,i.id)=(f.school_id,f.id,u.id,x.invoice)
  where a.stage_key='admitted' and a.revision=2 and a.applicant_name='Synthetic V101 New Applicant'
    and u.display_name=a.applicant_name and u.student_number='QA-V101-NEW-LEARNER'
    and s.form_id='ae010000-0000-4000-8007-000000000001'
    and gl.revoked_at is null and m.active and isfinite(gl.verified_at)
    and s.submitted_at<=en.enrolled_at and en.enrolled_at<=gl.verified_at
    and gl.verified_at<=pl.placed_at and pl.placed_at<=i.created_at and i.created_at<=i.issued_at
    and pl.year_id='ae010000-0000-4000-8001-000000000001'
    and pl.class_id='ae010000-0000-4000-8002-000000000001'
    and cfg.timezone='Asia/Kolkata' and f.label='QA V101 New Fee Plan'
    and i.currency=f.currency and i.currency='INR' and f.published and f.revision=1
    and i.state='ISSUED' and i.revision=1 and isfinite(i.issued_at)
), evidence as (
  select r.id
  from lineage l cross join input x
  join public.fee_recorded_payment r on (r.school_id,r.invoice_id,r.id,r.operation_id)
      =(l.school_id,l.invoice,x.payment,x.operation)
  join public.audit_event e on (e.school_id,e.resource_id,e.target_resource_id,e.actor_subject,e.action)
      =(l.school_id,r.id,l.invoice,x.recorder,'fees.payment.offline-recorded')
  where l.learner=x.statement_learner and l.invoice=x.statement_invoice
    and (r.operation_id,l.currency,r.received_on,r.amount_minor)
      =(x.statement_operation,x.statement_currency,x.statement_received_on,x.statement_minor)
    and r.receipt_reference='RCPT-'||upper(replace(cast(r.id as text),'-',''))
    and r.method='CASH' and r.amount_minor>0
    and r.amount_minor<=(
      select sum(fl.amount_minor) from public.fee_invoice_line fl
      where (fl.school_id,fl.invoice_id)=(l.school_id,l.invoice))
    and isfinite(r.created_at) and r.created_at>=l.issued_at
    and r.created_at<statement_timestamp()
    and r.received_on between cast(timezone(l.timezone,l.issued_at) as date) and cast(timezone(l.timezone,r.created_at) as date)
    and e.occurred_at=r.created_at and e.target_subject is null
    and e.attendance_session_date is null and e.attendance_status is null and e.attendance_revision is null
    and length(x.recorder) between 1 and 255
    and not exists(select 1 from public.qa_v101_actors a where a.subject=x.recorder)
)
select case when
  current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
  and current_setting('transaction_read_only')='on'
  and current_setting('transaction_isolation')='repeatable read'
  and (select count(*) from public.qa_v101_actors)=5
  and (select count(*) from lineage)=1 and (select count(*) from evidence)=1
  and (select count(*) from public.fee_recorded_payment)=1
  and not exists(select 1 from public.fee_recorded_payment_reversal)
  and (select count(*) from public.audit_event
       where action in ('fees.payment.offline-recorded','fees.payment.offline-reversed'))=1
  and not exists(select 1 from public.class_attendance)
  and not exists(select 1 from public.attendance_correction)
  and not exists(select 1 from public.reviewed_attendance_receipt)
  and not exists(select 1 from public.audit_event where action like 'academic.attendance.%')
  then 'pre_attendance_exact_offline_receipt_ready' else 'unverified' end;
commit;
