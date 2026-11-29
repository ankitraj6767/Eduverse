-- Optional extension only after the normal active-report class setup and before
-- the first signed attendance/report request. Same disposable V101 stack.
-- psql -X -qAt -v ON_ERROR_STOP=1 -v active_report_local_day=YYYY-MM-DD.
-- No attendance, learner, correction, audit or report rows are preseeded.
begin isolation level repeatable read;
set local search_path=pg_catalog,public;
create temporary table qa_active_attendance_day on commit drop
 as select :'active_report_local_day'::date as school_day;

do $exact$
declare
  school_id_fixture constant uuid:='ab100000-0000-4000-8000-000000000001';
  year_id_fixture constant uuid:='ae010000-0000-4000-8001-000000000001';
  class_id_fixture constant uuid:='ae010000-0000-4000-8002-000000000001';
  teacher_role constant uuid:='ae0b0000-0000-4000-8010-000000000002';
  reviewer_role constant uuid:='ae0b0000-0000-4000-8010-000000000001';
  teacher text;
  reviewer text;
  publisher text;
  reviewed_day date;
begin
  if current_user<>'edu_migrate' or session_user<>'edu_migrate' or current_database()<>'eduverse'
     or to_regclass('public.qa_v102_identity') is not null
     or to_regclass('public.qa_active_retention_basis') is not null
     or to_regclass('public.qa_active_attendance_retention_basis') is not null then
    raise exception 'Attendance overlay requires the disposable owner and the new active-report branch';
  end if;
  select subject into strict teacher from public.qa_v101_actors where actor='decision';
  select subject into strict reviewer from public.qa_v101_actors where actor='registrar';
  select subject into strict publisher from public.qa_v101_actors where actor='finance';
  select school_day into strict reviewed_day from pg_temp.qa_active_attendance_day;
  if not isfinite(reviewed_day)
    or not exists(select from public.school s inner join public.academic_term t on t.school_id=s.id
        where s.id=school_id_fixture and s.active and s.timezone='Asia/Kolkata' and s.slug='cedar-school'
          and t.year_id=year_id_fixture and t.id='ae0b0000-0000-4000-8001-000000000001'
          and t.starts_on=reviewed_day and t.ends_on=reviewed_day
          and reviewed_day=(clock_timestamp() at time zone s.timezone)::date)
    or (select count(*) from public.audit_event)<>13
    or (select count(*) from public.student_placement)<>1
    or not exists(select from public.student_placement p
      join public.admission_enrollment e on (e.school_id,e.student_id)=(p.school_id,p.student_id)
      join public.public_admission_submission s on (s.school_id,s.case_id)=(e.school_id,e.case_id)
      where (p.school_id,p.year_id,p.class_id)=(school_id_fixture,year_id_fixture,class_id_fixture)
        and s.form_id='ae010000-0000-4000-8007-000000000001')
    or exists(select from public.student_promotion)
    or exists(select from public.class_attendance)
    or exists(select from public.attendance_correction)
    or exists(select from public.reviewed_attendance_receipt)
    or exists(select from public.exam_session)
    or exists(select from public.school_report_card)
    or not exists(select from public.school_module_catalog where module_key='attendance' and default_enabled)
    or exists(select from public.school_module_setting where school_id=school_id_fixture and module_key in
      ('attendance','attendance-corrections-required','attendance_reviewed_batches')) then
    raise exception 'Attendance overlay requires one original enrolled learner, real current term and untouched attendance/report';
  end if;
  if (select count(*) from public.class_staff)<>2
    or (select count(*) from public.class_staff where (school_id,year_id,class_id)=(school_id_fixture,year_id_fixture,class_id_fixture)
       and not can_mark_attendance and subject in(teacher,publisher))<>2
    or (select count(*) from public.membership_role where school_id=school_id_fixture
      and (subject,role_id) in ((teacher,teacher_role),(reviewer,reviewer_role)))<>2
    or exists(select from public.membership_role a join public.role_permission g
         on (g.school_id,g.role_id)=(a.school_id,a.role_id)
         where a.school_id=school_id_fixture and a.subject in (teacher,reviewer,publisher)
           and g.permission in ('attendance.manage','attendance.corrections.request','attendance.corrections.decide')) then
    raise exception 'Attendance overlay requires exact existing classroom assignments and no broad or prior correction authority';
  end if;

  update public.class_staff set can_mark_attendance=true
   where (school_id,year_id,class_id,subject)=(school_id_fixture,year_id_fixture,class_id_fixture,teacher)
     and not can_mark_attendance;
  if not found then raise exception 'Original-class recorder not present'; end if;
  insert into public.class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
   values(school_id_fixture,year_id_fixture,class_id_fixture,reviewer,false);
  insert into public.role_permission(school_id,role_id,permission) values
   (school_id_fixture,teacher_role,'attendance.corrections.request'),
   (school_id_fixture,reviewer_role,'attendance.corrections.decide');
end
$exact$;
commit;
