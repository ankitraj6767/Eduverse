-- Private owner read-only exact comparison; only a fixed category leaves the launcher.
begin transaction read only;
with payment as (
 select p.* from fee_recorded_payment p join fee_invoice i on (p.school_id,p.invoice_id)=(i.school_id,i.id)
 join school s on s.id=p.school_id
 where p.school_id='ab100000-0000-4000-8000-000000000001' and p.invoice_id='af720000-0000-4000-8000-000000000010' and i.student_id='af720000-0000-4000-8000-000000000004'
 and p.operation_id::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 and p.id::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 and p.method='CASH' and p.amount_minor=501 and p.receipt_reference='RCPT-'||upper(replace(p.id::text,'-',''))
 and p.created_at>=i.issued_at and p.received_on=(select due_on from fee_invoice_line l where (l.school_id,l.invoice_id,l.position)=(i.school_id,i.id,1))
 and p.received_on between (i.issued_at at time zone s.timezone)::date and (p.created_at at time zone s.timezone)::date
), reversal as (
 select r.* from fee_recorded_payment_reversal r join payment p
 on (r.school_id,r.invoice_id,r.payment_id)=(p.school_id,p.invoice_id,p.id)
 where r.reason='Synthetic duplicate receipt' and r.reversed_at>=p.created_at
), exact_audits as (
 select a.id,a.action from audit_event a join payment p on a.school_id=p.school_id and a.resource_id=p.id and a.target_resource_id=p.invoice_id
 where (a.actor_subject=:'fee_recorder' and a.action='fees.payment.offline-recorded')
 or (a.actor_subject=:'fee_reverser' and a.action='fees.payment.offline-reversed')
), current_setup as (select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan x) fee_plan,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan_line x) fee_plan_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice x) fee_invoice,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice_line x) fee_invoice_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_case x) admission_case,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_document x) admission_document,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_release_signal x) school_report_release_signal,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_signal_recipient x) school_report_signal_recipient,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x where not exists(select 1 from exact_audits a where a.id=x.id)) audits
)
select case when
 (select count(*) from fee_recorded_payment)=1 and (select count(*) from payment)=1
 and (select count(*) from fee_recorded_payment_reversal)=1 and (select count(*) from reversal)=1
 and (select count(*) from exact_audits)=2
 and (select count(*) from exact_audits where action='fees.payment.offline-recorded')=1
 and (select count(*) from exact_audits where action='fees.payment.offline-reversed')=1
 and (select count(*) from public.qa_signed_recorded_fee_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_recorded_fee_baseline b)
 then 'unchanged' else 'unexpected change' end;
rollback;
