-- After the same signed registrar performs the synthetic promotion and the
-- same protected guardian reads the frozen original release again. Two
-- typed values from the separately validated signed receipt and original
-- registrar grant; no selector/row output. Disposable migration owner only.
begin isolation level repeatable read read only;
set local search_path = pg_catalog, public;
with exact as (
  select i.*,p.promoted_at,target.placed_at
  from public.qa_active_attendance_retention_basis i
  join public.student_promotion p on (p.school_id,p.student_id,p.source_year_id,p.target_year_id,p.target_class_id)
    =(i.school,i.learner,i.source_year,i.target_year,i.target_class)
  join public.student_placement target on (target.school_id,target.student_id,target.year_id,target.class_id)
    =(i.school,i.learner,i.target_year,i.target_class)
  join public.student_placement source on (source.school_id,source.student_id,source.year_id,source.class_id)
    =(i.school,i.learner,i.source_year,i.source_class)
  join public.school_report_card_review report on (report.school_id,report.card_id,report.released_version)
    =(i.school,i.card,i.report_version)
  join public.audit_event release on (release.school_id,release.id,release.resource_id,release.target_resource_id,release.occurred_at)
    =(i.school,i.release_event,i.card,i.learner,i.released_at) and release.action='reports.cards.release'
  where current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
    and p.promoted_at=:'result_promoted_at'::timestamptz
    and i.registrar=:'result_registrar_subject'::text
    and isfinite(p.promoted_at) and isfinite(target.placed_at) and
      i.released_at<target.placed_at and target.placed_at=p.promoted_at
    and (p.promoted_at at time zone i.zone)::date=i.local_day
    and (statement_timestamp() at time zone i.zone)::date=i.local_day
    and (select original_placement_digest from public.qa_active_attendance_retention_before)
        =encode(sha256(convert_to(to_jsonb(source)::text,'UTF8')),'hex')
), potential_new as (
  select e.* from public.audit_event e join exact i
    on (e.school_id,e.actor_subject,e.resource_id,e.target_resource_id)
      =(i.school,i.registrar,i.learner,i.target_class)
    and e.action in('academic.student.placed','academic.student.promoted')
    and isfinite(e.occurred_at) and e.occurred_at=i.promoted_at
    and (e.occurred_at at time zone i.zone)::date=i.local_day
    and e.target_subject is null and e.attendance_session_date is null
    and e.attendance_status is null and e.attendance_revision is null
), prior as (
  select e.* from public.audit_event e
  where not exists(select from potential_new n where n.id=e.id)
)
select case when
  (select count(*) from exact)=1
  and (select count(*) from public.student_promotion)=1
  and (select count(*) from public.student_placement)=2
  and (select array_agg(action order by action) from potential_new)
      =array['academic.student.placed','academic.student.promoted']::varchar[]
  and (select count(*) from prior)=27
  and (select earlier_audit_digest from public.qa_active_attendance_retention_before)=
    (select encode(sha256(convert_to(jsonb_agg(to_jsonb(r) order by r.id)::text,'UTF8')),'hex') from prior r)
  and (select protected_digest from public.qa_active_attendance_retention_before)=public.qa_active_attendance_retention_protected()
  then 'validated' else 'unverified' end;
commit;
