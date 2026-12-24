-- Private disposable owner comparison. Exact fixed outcome only.
begin transaction read only;
with corrected as (
 select * from attendance_correction
 where (school_id,year_id,class_id,student_id,session_date)=('ab100000-0000-4000-8000-000000000001'::uuid,'af730000-0000-4000-8000-000000000003'::uuid,'af730000-0000-4000-8000-000000000004'::uuid,'af730000-0000-4000-8000-000000000006'::uuid,date '2025-07-10')
 and original_status='ABSENT' and requested_status='PRESENT' and original_revision=1 and revision=1
 and request_subject=:'att_requester' and decision_subject=:'att_reviewer' and decided_at>=created_at
 and id::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 and ((state='REJECTED' and reason='Synthetic correction first request' and decision_reason='Synthetic independent rejection')
 or (state='APPROVED' and reason='Synthetic correction second request' and decision_reason='Synthetic independent approval'))
), exact_audits as (
 select a.id,a.action from audit_event a join corrected c on a.school_id=c.school_id and a.resource_id=c.id and a.target_resource_id=c.student_id
 where (a.actor_subject=:'att_requester' and a.action='academic.attendance.correction-requested')
 or (a.actor_subject=:'att_reviewer' and ((c.state='REJECTED' and a.action='academic.attendance.correction-rejected') or (c.state='APPROVED' and a.action='academic.attendance.correction-approved')))
 union all
 select a.id,a.action from audit_event a join corrected c on c.state='APPROVED' and a.school_id=c.school_id and a.resource_id=c.student_id and a.target_resource_id=c.class_id and a.attendance_session_date=c.session_date
 where a.actor_subject=:'att_reviewer' and a.action='academic.attendance.correction-applied' and a.attendance_status='PRESENT' and a.attendance_revision=2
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
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x where not (x.school_id,x.year_id,x.class_id,x.student_id,x.session_date)=('ab100000-0000-4000-8000-000000000001'::uuid,'af730000-0000-4000-8000-000000000003'::uuid,'af730000-0000-4000-8000-000000000004'::uuid,'af730000-0000-4000-8000-000000000006'::uuid,date '2025-07-10')) class_attendance,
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
 (select count(*) from attendance_correction)=2
 and (select count(*) from corrected)=2
 and (select count(*) from corrected where state='APPROVED')=1 and (select count(*) from corrected where state='REJECTED')=1
 and (select decided_at from corrected where state='REJECTED') <= (select created_at from corrected where state='APPROVED')
 and not exists(select 1 from corrected c where
  (select count(*) from audit_event a where a.school_id=c.school_id and a.resource_id=c.id and a.target_resource_id=c.student_id and a.actor_subject=:'att_requester' and a.action='academic.attendance.correction-requested') <> 1
  or (select count(*) from audit_event a where a.school_id=c.school_id and a.resource_id=c.id and a.target_resource_id=c.student_id and a.actor_subject=:'att_reviewer' and a.action=case when c.state='REJECTED' then 'academic.attendance.correction-rejected' else 'academic.attendance.correction-approved' end) <> 1)
 and (select count(*) from class_attendance)=4
 and (select count(*) from class_attendance x where (x.school_id,x.year_id,x.class_id,x.student_id,x.session_date)=('ab100000-0000-4000-8000-000000000001'::uuid,'af730000-0000-4000-8000-000000000003'::uuid,'af730000-0000-4000-8000-000000000004'::uuid,'af730000-0000-4000-8000-000000000006'::uuid,date '2025-07-10') and status='PRESENT' and revision=2)=1
 and (select count(*) from exact_audits)=5
 and (select count(distinct id) from exact_audits)=5
 and (select count(*) from exact_audits where action='academic.attendance.correction-requested')=2
 and (select count(*) from exact_audits where action='academic.attendance.correction-rejected')=1
 and (select count(*) from exact_audits where action='academic.attendance.correction-approved')=1
 and (select count(*) from exact_audits where action='academic.attendance.correction-applied')=1
 and (select count(*) from public.qa_signed_attendance_correction_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_attendance_correction_baseline b)
 then 'unchanged' else 'unexpected change' end;
rollback;
