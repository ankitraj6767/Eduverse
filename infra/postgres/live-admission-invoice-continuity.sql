-- V102 continuation: only a fresh disposable V101 database and the same five signed users.
-- First seed demo-school and the unchanged V101 SQL. Run the exact frozen V101 signed tests and
-- SELECT public.qa_v101_admission_invoice_bridge_audit(); expect 'unchanged' BEFORE applying this fixture.
-- This fixture checks V101 again before changing any seed options. The V101 scenario must not be run again afterward.
-- Standard signer roles retain V101 duties. Only the reviewer signer gets a separate exact class_staff marking
-- assignment; this person is also the V101 admissions decision actor, but cannot promote or bill.
-- On trusted Node 24, same fixed loopback stack, reuse the same fresh 0600 signer file in its owned real 0700 dir:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_ADMISSION_INVOICE_CONTINUITY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-admission-invoice-continuity-live/historical.test.mjs
-- Then as migration owner: SELECT public.qa_v102_admission_invoice_continuity_audit(); expect 'unchanged'.
-- No product feature changes, outside provider, documents, payment movement or communication.
begin;
do $check$
begin
 if public.qa_v101_admission_invoice_bridge_audit() is distinct from 'unchanged'
    or exists(select 1 from class_attendance) or exists(select 1 from student_promotion)
    or exists(select 1 from class_staff) then
  raise exception 'Complete only the exact V101 signed bridge and owner audit before the continuation';
 end if;
 if date '2026-11-20'>(now() at time zone 'Asia/Kolkata')::date then
  raise exception 'Synthetic attendance day must not be in the future';
 end if;
end
$check$;

-- V101's 2027 fee schedule, ids, class, year end and financial rows are untouched.
-- Lower only the disposable source-year start after V101 evidence passes so a fixed
-- non-future school date is eligible. This is not an enrollment effective-date claim.
do $date$
begin
 update academic_year set starts_on=date '2026-01-01'
 where school_id='ab100000-0000-4000-8000-000000000001'
   and id='ae010000-0000-4000-8001-000000000001'
   and starts_on=date '2027-01-01' and ends_on=date '2027-12-31';
 if not found then raise exception 'Expected exact V101 date fixture'; end if;
end
$date$;
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ae020000-0000-4000-8001-000000000001','QA V102 Successor Year','2028-01-01','2028-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ae020000-0000-4000-8001-000000000001','ae020000-0000-4000-8002-000000000001','QA V102 Successor Class','B'),
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001','ae020000-0000-4000-8002-000000000002','QA V102 Unassigned Class','C');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
select 'ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001','ae010000-0000-4000-8002-000000000001',subject,true
from public.qa_v101_actors where actor='decision';

create table public.qa_v102_identity as
 select a.school_id,a.id case_id,e.student_id,i.id invoice_id,g.subject guardian_subject
 from public_admission_submission s
 join admission_case a on (a.school_id,a.id)=(s.school_id,s.case_id)
 join admission_enrollment e on (e.school_id,e.case_id)=(a.school_id,a.id)
 join guardian_relationship g on (g.school_id,g.student_id,g.subject)=(e.school_id,e.student_id,s.applicant_subject)
 join fee_invoice i on (i.school_id,i.student_id)=(e.school_id,e.student_id)
 where s.form_id='ae010000-0000-4000-8007-000000000001' and i.state='ISSUED';
revoke all on table public.qa_v102_identity from public,edu_app;

-- Keep full original rows including IDs, trusted instants, financial line positions,
-- role gates, retained case and invite records; audit returns a coarse boolean word.
create function public.qa_v102_protected_rows() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'prior_controls', public.qa_v101_controls(),
  'case_rows',(select jsonb_agg(to_jsonb(t) order by school_id,id) from admission_case t),
  'case_history',(select jsonb_agg(to_jsonb(t) order by school_id,case_id,revision) from admission_case_history t),
  'submission',(select jsonb_agg(to_jsonb(t) order by school_id,case_id) from public_admission_submission t),
  'enrollment',(select jsonb_agg(to_jsonb(t) order by school_id,case_id) from admission_enrollment t),
  'invites',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_member_invite t),
  'students',(select jsonb_agg(to_jsonb(t) order by school_id,id) from student t),
  'memberships',(select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t),
  'links',(select jsonb_agg(to_jsonb(t) order by school_id,student_id,subject) from guardian_relationship t),
  'years',(select jsonb_agg(to_jsonb(t) order by school_id,id) from academic_year t),
  'classes',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,id) from academic_class t),
  'assignments',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,class_id,subject) from class_staff t),
  'settings',(select jsonb_agg(to_jsonb(t) order by school_id,module_key) from school_module_setting t),
  'original_placements',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,student_id) from student_placement t where not exists (
    select 1 from public.qa_v102_identity x where (t.school_id,t.student_id)=(x.school_id,x.student_id)
      and t.year_id='ae020000-0000-4000-8001-000000000001' and t.class_id='ae020000-0000-4000-8002-000000000001'
  )),
  'plans',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_plan t),
  'plan_lines',(select jsonb_agg(to_jsonb(t) order by school_id,plan_id,position) from fee_plan_line t),
  'invoices',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_invoice t),
  'invoice_lines',(select jsonb_agg(to_jsonb(t) order by school_id,invoice_id,position) from fee_invoice_line t)
 )
$qa$;
revoke all on function public.qa_v102_protected_rows() from public,edu_app;
create table public.qa_v102_before as select public.qa_v102_protected_rows() contents;
create table public.qa_v102_audits_before as select * from audit_event;
revoke all on table public.qa_v102_before,public.qa_v102_audits_before from public,edu_app;

create function public.qa_v102_admission_invoice_continuity_audit() returns text language sql stable as $qa$
 with r as (
   select (select subject from public.qa_v101_actors where actor='registrar') registrar,
          (select subject from public.qa_v101_actors where actor='decision') teacher
 ), expected as (
   select x.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id,
     e.target_subject,e.attendance_session_date,e.attendance_status,e.attendance_revision
   from public.qa_v102_identity x cross join r cross join lateral (values
    (r.teacher,'academic.attendance.marked',x.student_id,'ae010000-0000-4000-8002-000000000001'::uuid,
      null::text,date '2026-11-20','PRESENT',1::bigint),
    (r.registrar,'academic.student.placed',x.student_id,'ae020000-0000-4000-8002-000000000001',
      null,null,null,null),
    (r.registrar,'academic.student.promoted',x.student_id,'ae020000-0000-4000-8002-000000000001',
      null,null,null,null)
   ) e(actor_subject,action,resource_id,target_resource_id,target_subject,attendance_session_date,attendance_status,attendance_revision)
 ), added as (
   select school_id,actor_subject,action,resource_id,target_resource_id,target_subject,
     attendance_session_date,attendance_status,attendance_revision
   from audit_event a where not exists(select 1 from public.qa_v102_audits_before b where a.id=b.id)
 )
 select case when
       (select count(*) from public.qa_v102_identity)=1
   and (select contents from public.qa_v102_before)=public.qa_v102_protected_rows()
   and (select count(*) from public.qa_v102_audits_before)=13
   and (select count(*) from audit_event)=16
   and not exists (select * from public.qa_v102_audits_before except all select * from audit_event)
   and not exists ((select * from expected except all select * from added)
        union all (select * from added except all select * from expected))
   and (select count(*) from class_attendance)=1
   and exists(select 1 from class_attendance a join public.qa_v102_identity x on (a.school_id,a.student_id)=(x.school_id,x.student_id)
      where a.year_id='ae010000-0000-4000-8001-000000000001' and a.class_id='ae010000-0000-4000-8002-000000000001'
        and a.session_date=date '2026-11-20' and a.status='PRESENT' and a.revision=1)
   and (select count(*) from student_placement)=2
   and (select count(*) from student_promotion)=1
   and exists(select 1 from student_promotion p join public.qa_v102_identity x on (p.school_id,p.student_id)=(x.school_id,x.student_id)
      where p.source_year_id='ae010000-0000-4000-8001-000000000001'
        and p.target_year_id='ae020000-0000-4000-8001-000000000001'
        and p.target_class_id='ae020000-0000-4000-8002-000000000001')
   and not exists(select 1 from fee_recorded_payment)
   and not exists(select 1 from fee_recorded_payment_reversal)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v102_admission_invoice_continuity_audit() from public,edu_app;
commit;
