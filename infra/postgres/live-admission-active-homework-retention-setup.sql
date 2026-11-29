-- Only on the same disposable V101 -> active-report stack, AFTER signed
-- homework, attendance-inclusive report and independent homework owner SQL returns
-- 'validated'. Supply the same canonical 14 selectors and prior digest to
-- psql -X -qAt -v ON_ERROR_STOP=1 over stdin. No selectors/rows are printed.
-- This is not followed by the separate historical V102–V104 fixture.
begin isolation level repeatable read;
set local search_path = pg_catalog, public;

create temporary table qa_active_homework_retention_input on commit drop as
select :'school'::uuid school, :'case_id'::uuid case_id, :'learner'::uuid learner,
  :'source_year'::uuid source_year, :'source_class'::uuid source_class,
  :'source_term'::uuid source_term, :'card'::uuid card, :'report_version'::bigint report_version,
  :'exam'::uuid exam, :'mark_version'::bigint mark_version,
  :'guardian_subject'::text guardian_subject, :'publisher_subject'::text publisher_subject,
  :'school_today'::date local_day, :'time_zone'::text zone,
  :'prior_audit_digest'::text prior_audit_digest;

do $basis$
begin
    if current_user <> 'edu_migrate' or session_user <> 'edu_migrate' or current_database() <> 'eduverse'
      or to_regclass('public.qa_v102_identity') is not null
      or to_regclass('public.qa_active_retention_basis') is not null
      or to_regclass('public.qa_active_attendance_retention_basis') is not null
      or to_regclass('public.qa_active_homework_retention_basis') is not null then
       raise exception 'Active report retention requires the distinct disposable migration owner checkpoint';
    end if;
    if (select count(*) from public.student_placement)<>1
      or exists(select 1 from public.student_promotion)
      or (select count(*) from public.class_attendance)<>1
      or (select count(*) from public.attendance_correction)<>1
      or (select count(*) from public.school_report_attendance_evidence)<>1
      or exists(select from public.reviewed_attendance_receipt)
      or exists(select 1 from public.fee_recorded_payment)
      or exists(select 1 from public.fee_recorded_payment_reversal)
      or (select count(*) from public.student_account)<>1
      or (select count(*) from public.class_homework)<>1
      or (select count(*) from public.homework_submission)<>1
      or exists(select from public.homework_feedback)
      or (select count(*) from public.audit_event)<>33 then
       raise exception 'Complete the verified active report before configuring an untouched successor';
    end if;
end
$basis$;

-- Rebind the exact checked request lineage to the previously validated
-- report and existing owner audit. This deliberately does not reimplement
-- the original validated ten-event audit; run it in the launcher first.
create table public.qa_active_homework_retention_basis as
with resolved as (
  select i.*, a.subject registrar, t.id template, e.id release_event, e.occurred_at released_at
  from pg_temp.qa_active_homework_retention_input i
  join public.school s on s.id=i.school and s.active and s.timezone=i.zone
  join public.academic_year yr on (yr.school_id,yr.id)=(s.id,i.source_year)
  join public.academic_term tr on (tr.school_id,tr.year_id,tr.id)=(yr.school_id,yr.id,i.source_term)
  join public.admission_enrollment en on (en.school_id,en.case_id,en.student_id)=(i.school,i.case_id,i.learner)
  join public.public_admission_submission sub on (sub.school_id,sub.case_id,sub.applicant_subject)
    =(en.school_id,en.case_id,i.guardian_subject)
  join public.student_placement p on (p.school_id,p.student_id,p.year_id,p.class_id)
    =(en.school_id,en.student_id,i.source_year,i.source_class)
  join public.guardian_relationship gr on (gr.school_id,gr.student_id,gr.subject)
    =(p.school_id,p.student_id,i.guardian_subject) and gr.revoked_at is null
  join public.qa_v101_actors g on g.actor='guardian' and g.subject=gr.subject
  join public.qa_v101_actors f on f.actor='finance' and f.subject=i.publisher_subject
  join public.qa_v101_actors a on a.actor='registrar'
  join public.school_membership gm on (gm.school_id,gm.subject)=(gr.school_id,gr.subject) and gm.active
  join public.exam_session x on (x.school_id,x.year_id,x.class_id,x.term_id,x.id)
    =(i.school,i.source_year,i.source_class,i.source_term,i.exam) and x.exam_on=i.local_day
  join public.exam_mark m on (m.school_id,m.exam_id,m.student_id,m.released_version)
    =(x.school_id,x.id,i.learner,i.mark_version)
  join public.school_report_card c on (c.school_id,c.student_id,c.year_id,c.class_id,c.term_id,c.id)
    =(i.school,i.learner,i.source_year,i.source_class,i.source_term,i.card)
  join public.school_report_card_review w on (w.school_id,w.card_id,w.released_version)
    =(c.school_id,c.id,i.report_version)
  join public.school_report_card_revision r on (r.school_id,r.card_id,r.version)
    =(w.school_id,w.card_id,w.released_version)
  join public.report_card_template t on (t.school_id,t.id)=(r.school_id,r.template_id)
  join public.qa_active_homework_basis hb on (hb.school,hb.case_id,hb.learner,hb.source_year,hb.source_class,hb.source_term,hb.school_day)
    =(i.school,i.case_id,i.learner,i.source_year,i.source_class,i.source_term,i.local_day)
  join public.student_account ha on (ha.school_id,ha.student_id,ha.subject)=(hb.school,hb.learner,hb.learner_subject)
    and ha.revoked_at is null
  join public.class_homework hw on (hw.school_id,hw.year_id,hw.class_id,hw.term_id,hw.subject_id)
    =(hb.school,hb.source_year,hb.source_class,hb.source_term,hb.subject_id)
    and hw.revision=1 and hw.published and hw.due_on=i.local_day
  join public.homework_submission hs on (hs.school_id,hs.homework_id,hs.student_id)=(hb.school,hw.id,hb.learner)
    and hs.revision=1 and hs.answer='Synthetic active-class learner answer.'
  join public.audit_event e on (e.school_id,e.resource_id,e.target_resource_id,e.action,e.actor_subject)
    =(c.school_id,c.id,c.student_id,'reports.cards.release',f.subject)
  where i.school='ab100000-0000-4000-8000-000000000001'
    and i.source_year='ae010000-0000-4000-8001-000000000001'
    and i.source_class='ae010000-0000-4000-8002-000000000001'
    and i.source_term='ae0b0000-0000-4000-8001-000000000001'
    and i.zone='Asia/Kolkata' and i.local_day=(clock_timestamp() at time zone i.zone)::date
    and i.report_version=1 and i.mark_version=1
    and i.prior_audit_digest ~ '^[a-f0-9]{64}$'
    and yr.ends_on=date '2027-12-31' and tr.starts_on=i.local_day and tr.ends_on=i.local_day
    and sub.form_id='ae010000-0000-4000-8007-000000000001'
    and t.template_key='qa-active-original-class'
    and r.snapshot->'attendance'='[{"status":"PRESENT","recordedDays":1}]'::jsonb
    and exists(select from public.class_attendance att join public.attendance_correction cor
        on (cor.school_id,cor.year_id,cor.class_id,cor.student_id,cor.session_date)
          =(att.school_id,att.year_id,att.class_id,att.student_id,att.session_date)
        where (att.school_id,att.year_id,att.class_id,att.student_id,att.session_date)
          =(i.school,i.source_year,i.source_class,i.learner,i.local_day)
          and att.status='PRESENT' and att.revision=2 and cor.state='APPROVED' and cor.revision=1
          and cor.request_subject=(select subject from public.qa_v101_actors where actor='decision')
          and cor.decision_subject=a.subject)
    and isfinite(e.occurred_at) and (e.occurred_at at time zone i.zone)::date=i.local_day
    and isfinite(hs.submitted_at) and hs.submitted_at<e.occurred_at
    and isfinite(gr.verified_at) and gr.verified_at<=e.occurred_at and p.placed_at<=e.occurred_at
    and not exists(select from public.academic_year successor
        where successor.school_id=i.school and successor.starts_on>yr.ends_on)
)
select h.school,h.case_id,h.learner,h.source_year,h.source_class,h.source_term,h.card,h.report_version,h.exam,
  h.mark_version,h.registrar,h.local_day,h.zone,h.template,h.release_event,h.released_at,
  'ae0c0000-0000-4000-8001-000000000001'::uuid target_year,
  'ae0c0000-0000-4000-8002-000000000001'::uuid target_class
from resolved h
cross join lateral (
  select count(*) as pre_count,
    encode(sha256(convert_to(jsonb_agg(to_jsonb(j) order by j.id)::text,'UTF8')),'hex') as pre_digest
  from public.audit_event j
  where (j.resource_id not in(h.card,h.exam,h.template) or j.resource_id is null)
    and j.action not in('academic.attendance.marked','academic.attendance.correction-requested',
       'academic.attendance.correction-applied','academic.attendance.correction-approved',
       'school.student-account.invite-issued','school.student-account.linked',
       'academic.homework.created','academic.homework.published','academic.homework.submitted')
    and not (j.action='school.invite.redeemed' and j.target_subject=(select b.learner_subject
                         from public.qa_active_homework_basis b where (b.school,b.learner)=(h.school,h.learner)))
) prior
where prior.pre_count=13 and prior.pre_digest=h.prior_audit_digest;
revoke all on table public.qa_active_homework_retention_basis from public,edu_app;

do $exact$
begin
  if (select count(*) from public.qa_active_homework_retention_basis)<>1 then
     raise exception 'Exact same learner, released report and prior audit checkpoint not found';
  end if;
end
$exact$;

insert into public.academic_year(school_id,id,label,starts_on,ends_on)
 select school,target_year,'Synthetic active report successor year',date '2028-01-01',date '2028-12-31'
 from public.qa_active_homework_retention_basis;
insert into public.academic_class(school_id,year_id,id,label,section)
 select school,target_year,target_class,'Synthetic active report successor class','B'
 from public.qa_active_homework_retention_basis;

-- Owner-only, no caller-selected relation names. The digests preserve exact
-- row contents, including old instants and scoped settings, without
-- materializing protected report/admission/guardian rows in another table.
create function public.qa_active_homework_retention_protected()
returns text language plpgsql stable set search_path=pg_catalog,public set timezone='UTC' as $digest$
declare
  rel text;
  fingerprint text;
  fingerprints jsonb:='{}'::jsonb;
begin
  foreach rel in array array[
    'school','school_membership','school_role','membership_role','role_permission',
    'school_module_setting','student','student_account','guardian_relationship','school_member_invite',
    'admission_case','admission_case_history','public_admission_submission','admission_enrollment',
    'admission_document','admission_document_verdict','admission_document_blob',
    'academic_year','academic_class','academic_term','academic_subject','class_staff','class_attendance',
    'attendance_correction','reviewed_attendance_receipt',
    'class_homework','homework_submission','homework_feedback','school_graduation_record',
    'fee_plan','fee_plan_line','fee_invoice','fee_invoice_line','fee_recorded_payment','fee_recorded_payment_reversal',
    'exam_session','exam_mark_policy','exam_mark','exam_mark_version','exam_mark_delivery','exam_grading_scale',
    'report_card_template','report_card_template_section','school_report_card','school_report_card_revision',
    'school_report_card_review','school_report_attendance_evidence','school_report_release_signal','school_report_signal_recipient'
  ] loop
    execute format(
      'select encode(sha256(convert_to(coalesce(jsonb_agg(row_hash order by row_hash)::text,''[]''),''UTF8'')),''hex'')
       from (select encode(sha256(convert_to(to_jsonb(t)::text,''UTF8'')),''hex'') collate "C" row_hash from public.%I t) h',
      rel
    ) into fingerprint;
    fingerprints:=fingerprints || jsonb_build_object(rel,fingerprint);
  end loop;
  return encode(sha256(convert_to(fingerprints::text,'UTF8')),'hex');
end
$digest$;
revoke all on function public.qa_active_homework_retention_protected() from public,edu_app;

create table public.qa_active_homework_retention_before as
 select public.qa_active_homework_retention_protected() protected_digest,
   (select encode(sha256(convert_to(to_jsonb(p)::text,'UTF8')),'hex')
      from public.student_placement p
      join public.qa_active_homework_retention_basis i on (i.school,i.learner,i.source_year,i.source_class)
          =(p.school_id,p.student_id,p.year_id,p.class_id)) original_placement_digest,
   (select encode(sha256(convert_to(jsonb_agg(to_jsonb(e) order by e.id)::text,'UTF8')),'hex')
      from public.audit_event e) earlier_audit_digest;
revoke all on table public.qa_active_homework_retention_before from public,edu_app;
commit;
