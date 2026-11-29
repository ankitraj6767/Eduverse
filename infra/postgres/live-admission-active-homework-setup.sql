-- Opt-in only, after the exact active report + attendance fixture setup
-- but before any attendance/homework/report actions. Owner prepares scope
-- for a separately minted, net-new synthetic learner. Never seeds proof rows.
-- psql -X -qAt -v ON_ERROR_STOP=1, active_report_local_day + learner_subject.
begin isolation level repeatable read;
set local search_path=pg_catalog,public;
create temporary table qa_active_homework_input on commit drop as
  select :'active_report_local_day'::date as school_day, :'learner_subject'::uuid::text as subject;

do $check$
declare
  src record;
begin
  if current_user<>'edu_migrate' or session_user<>'edu_migrate' or current_database()<>'eduverse'
    or to_regclass('public.qa_v102_identity') is not null
    or to_regclass('public.qa_active_retention_basis') is not null
    or to_regclass('public.qa_active_attendance_retention_basis') is not null
    or to_regclass('public.qa_active_homework_basis') is not null then
    raise exception 'Active homework requires the distinct disposable pre-report owner session';
  end if;
  select * into strict src from pg_temp.qa_active_homework_input;
  if not isfinite(src.school_day) or src.school_day<>(clock_timestamp() at time zone 'Asia/Kolkata')::date
    or (select count(*) from public.qa_v101_actors)<>5
    or exists(select from public.qa_v101_actors a where a.subject=src.subject)
    or exists(select from public.school_membership m where m.subject=src.subject)
    or exists(select from public.school_member_invite m where m.redeemed_subject=src.subject)
    or exists(select from public.student_account)
    or (select count(*) from public.audit_event)<>13
    or (select count(*) from public.school_member_invite)<>1
    or (select count(*) from public.student_placement)<>1
    or exists(select from public.student_promotion)
    or exists(select from public.class_attendance)
    or exists(select from public.attendance_correction)
    or exists(select from public.class_homework)
    or exists(select from public.homework_submission)
    or exists(select from public.homework_feedback)
    or exists(select from public.exam_session)
    or exists(select from public.school_report_card) then
    raise exception 'Active homework requires one originally placed learner, new subject and no later actions';
  end if;
end
$check$;

-- Only exact selectors; no new school membership, invite, role or assignment is
-- granted to the learner here. A genuine verified signed redemption must do that.
create table public.qa_active_homework_basis as
select p.school_id as school, a.id as case_id,p.student_id as learner,p.year_id as source_year,
  p.class_id as source_class,t.id as source_term,u.id as subject_id,i.school_day,i.subject as learner_subject,
  reg.subject as registrar,author.subject as teacher
from pg_temp.qa_active_homework_input i
join public.school o on o.id='ab100000-0000-4000-8000-000000000001' and o.active and o.timezone='Asia/Kolkata'
join public.student_placement p on p.school_id=o.id and p.year_id='ae010000-0000-4000-8001-000000000001'
  and p.class_id='ae010000-0000-4000-8002-000000000001'
join public.student s on (s.school_id,s.id)=(p.school_id,p.student_id) and s.student_number='QA-V101-NEW-LEARNER'
join public.admission_enrollment e on (e.school_id,e.student_id)=(s.school_id,s.id)
join public.admission_case a on (a.school_id,a.id)=(e.school_id,e.case_id) and a.stage_key='admitted' and a.revision=2
join public.public_admission_submission sub on (sub.school_id,sub.case_id)=(a.school_id,a.id)
  and sub.form_id='ae010000-0000-4000-8007-000000000001'
join public.guardian_relationship g on (g.school_id,g.student_id,g.subject)=(p.school_id,p.student_id,sub.applicant_subject)
  and g.revoked_at is null
join public.qa_v101_actors guardian on guardian.actor='guardian' and guardian.subject=g.subject
join public.academic_term t on (t.school_id,t.year_id)=(p.school_id,p.year_id)
  and t.id='ae0b0000-0000-4000-8001-000000000001' and t.starts_on=i.school_day and t.ends_on=i.school_day
join public.academic_subject u on (u.school_id,u.year_id)=(p.school_id,p.year_id)
  and u.id='ae0b0000-0000-4000-8002-000000000001'
join public.qa_v101_actors reg on reg.actor='registrar'
join public.qa_v101_actors author on author.actor='decision'
join public.class_staff rv on (rv.school_id,rv.year_id,rv.class_id,rv.subject)=(p.school_id,p.year_id,p.class_id,reg.subject)
  and not rv.can_mark_attendance
join public.class_staff tc on (tc.school_id,tc.year_id,tc.class_id,tc.subject)=(p.school_id,p.year_id,p.class_id,author.subject)
  and tc.can_mark_attendance
join public.membership_role rm on rm.school_id=p.school_id and rm.subject=reg.subject
  and rm.role_id='ae0b0000-0000-4000-8010-000000000001'
join public.membership_role tm on tm.school_id=p.school_id and tm.subject=author.subject
  and tm.role_id='ae0b0000-0000-4000-8010-000000000002'
where not exists(select from public.membership_role mr join public.role_permission rt
    on (rt.school_id,rt.role_id)=(mr.school_id,mr.role_id)
    where mr.school_id=p.school_id and mr.subject=author.subject
      and rt.permission in('academics.manage','students.accounts.manage','academics.submissions.grade'))
  and not exists(select from public.role_permission q where q.school_id=p.school_id
    and q.permission in('students.accounts.manage','academics.assignments.manage','academics.submissions.read'));
revoke all on table public.qa_active_homework_basis from public,edu_app;

do $basis$
begin
  if (select count(*) from public.qa_active_homework_basis)<>1 then
      raise exception 'Original admitted pupil, attendance and scoped homework actor assignments are required';
  end if;
end
$basis$;

insert into public.role_permission(school_id,role_id,permission)
select school,'ae0b0000-0000-4000-8010-000000000001'::uuid,'students.accounts.manage'
from public.qa_active_homework_basis
union all
select b.school,'ae0b0000-0000-4000-8010-000000000002'::uuid,p.permission
from public.qa_active_homework_basis b
cross join (values('academics.assignments.manage'),('academics.submissions.read')) p(permission);
commit;
