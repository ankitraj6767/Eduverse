-- Optional V104 synthetic historical exam/report continuation, only on one disposable local stack.
-- First run frozen V101, V102 and V103 with all three owner audits in order. Do not rerun them after this overlay.
-- No new identities or external services: reuse all five original signers + the exactly verified V103 learner.
-- The existing reviewer/teacher marks and drafts, the independent registrar schedules/configures and approves,
-- and the existing finance signer doubles as publisher only in the exact source class (non-marking assignment).
-- Exam and report are created, then released after the earlier promotion using its retained source placement.
-- The synthetic historical term includes the existing 2026 mark and does not relabel the 2027 homework term.
-- With the same two fresh private files (0600, owned canonical 0700 parent), use trusted Node 24:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_PRIOR_FIXTURE="$prior_signers" \
--     EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_LEARNER_FIXTURE="$learner_signers" \
--     node --test --test-concurrency=1 apps/web/qa-admission-exam-report-continuity-live/retained-source.test.mjs
-- Final owner: SELECT public.qa_v104_admission_exam_report_continuity_audit(); expect 'unchanged'.
-- No PDF, custody, notifications, payment, providers, production deployment or chronological Scenario B claim.
begin;
do $prior$
begin
 if public.qa_v103_admission_homework_continuity_audit() is distinct from 'unchanged'
    or (select count(*) from public.qa_v103_actors)<>6
    or exists(select 1 from exam_session)
    or exists(select 1 from exam_mark_policy)
    or exists(select 1 from exam_mark)
    or exists(select 1 from exam_mark_version)
    or exists(select 1 from exam_mark_delivery)
    or exists(select 1 from exam_grading_scale)
    or exists(select 1 from report_card_template)
    or exists(select 1 from report_card_template_section)
    or exists(select 1 from school_report_card)
    or exists(select 1 from school_report_card_revision)
    or exists(select 1 from school_report_card_review)
    or exists(select 1 from school_report_attendance_evidence) then
  raise exception 'Complete the exact V103 proof and preceding owner audits before historical release';
 end if;
end
$prior$;
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
 values('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
 'ae040000-0000-4000-8001-000000000001','Synthetic V104 historical source term','2026-11-01','2026-12-31');
create temporary table qa_v104_roles(id uuid,label text,actor text,permissions text[]) on commit drop;
insert into qa_v104_roles values
 ('ae040000-0000-4000-8010-000000000001','Synthetic V104 scheduler and reviewer','registrar',
    array['exams.manage','exams.marks.approve','reports.cards.template','reports.cards.approve']),
 ('ae040000-0000-4000-8010-000000000002','Synthetic V104 assigned mark and report author','decision',
    array['exams.marks.enter','reports.cards.draft']),
 ('ae040000-0000-4000-8010-000000000003','Synthetic V104 exact historical publisher','finance',
    array['exams.marks.publish','reports.cards.publish']);
insert into school_role(school_id,id,label)
 select 'ab100000-0000-4000-8000-000000000001',id,label from qa_v104_roles;
insert into membership_role(school_id,subject,role_id)
 select 'ab100000-0000-4000-8000-000000000001',a.subject,r.id from qa_v104_roles r join public.qa_v103_actors a using(actor);
insert into role_permission(school_id,role_id,permission)
 select 'ab100000-0000-4000-8000-000000000001',id,p from qa_v104_roles cross join lateral unnest(permissions) u(p);
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
 select 'ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
   'ae010000-0000-4000-8002-000000000001',subject,false from public.qa_v103_actors where actor='finance';

-- Snapshot after fixture-only grants/term, before any V104 HTTP call. The V103 helper
-- preserves invoice, lines, attendance, both placements, promotion and private admissions.
-- Re-include its excluded legitimate new V103 account/invite and add homework content.
create function public.qa_v104_protected_rows() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'prior',public.qa_v103_protected_rows(),
  'members',(select jsonb_agg(to_jsonb(m) order by school_id,subject) from school_membership m),
  'invites',(select jsonb_agg(to_jsonb(i) order by school_id,id) from school_member_invite i),
  'student_accounts',(select jsonb_agg(to_jsonb(a) order by school_id,student_id) from student_account a),
  'homework',(select jsonb_agg(to_jsonb(h) order by school_id,id) from class_homework h),
  'answers',(select jsonb_agg(to_jsonb(s) order by school_id,homework_id,student_id) from homework_submission s),
  'feedback',(select jsonb_agg(to_jsonb(f) order by to_jsonb(f)) from homework_feedback f)
 )
$qa$;
revoke all on function public.qa_v104_protected_rows() from public,edu_app;
create table public.qa_v104_before as select public.qa_v104_protected_rows() contents;
create table public.qa_v104_audits_before as select * from audit_event;
revoke all on table public.qa_v104_before,public.qa_v104_audits_before from public,edu_app;
create function public.qa_v104_admission_exam_report_continuity_audit() returns text language sql stable as $qa$
 with r as (
   select (select subject from public.qa_v103_actors where actor='registrar') approver,
          (select subject from public.qa_v103_actors where actor='decision') author,
          (select subject from public.qa_v103_actors where actor='finance') publisher
 ), exact as (
   select x.school_id,x.student_id,e.id exam_id,t.id template_id,c.id card_id
   from public.qa_v102_identity x
   join student s on (s.school_id,s.id)=(x.school_id,x.student_id)
   join exam_session e on e.school_id=x.school_id
   join exam_mark_policy p on (p.school_id,p.exam_id)=(e.school_id,e.id)
   join exam_mark m on (m.school_id,m.exam_id,m.student_id)=(e.school_id,e.id,x.student_id)
   join exam_mark_version v on (v.school_id,v.exam_id,v.student_id,v.version)=(m.school_id,m.exam_id,m.student_id,m.released_version)
   join exam_mark_delivery d on (d.school_id,d.exam_id,d.student_id,d.mark_version)=(v.school_id,v.exam_id,v.student_id,v.version)
   join school_report_card c on (c.school_id,c.student_id,c.year_id,c.term_id,c.class_id)
       =(x.school_id,x.student_id,e.year_id,e.term_id,e.class_id)
   join school_report_card_review w on (w.school_id,w.card_id)=(c.school_id,c.id)
   join school_report_card_revision b on (b.school_id,b.card_id,b.version)=(c.school_id,c.id,w.released_version)
   join report_card_template t on (t.school_id,t.id)=(b.school_id,b.template_id)
   join school_report_attendance_evidence a on (a.school_id,a.card_id,a.report_version)=(b.school_id,b.card_id,b.version)
   join class_attendance h on (h.school_id,h.year_id,h.class_id,h.student_id)=(c.school_id,c.year_id,c.class_id,c.student_id)
   where e.year_id='ae010000-0000-4000-8001-000000000001'
     and e.class_id='ae010000-0000-4000-8002-000000000001'
     and e.term_id='ae040000-0000-4000-8001-000000000001'
     and e.subject_id='ae030000-0000-4000-8002-000000000001'
     and e.state='PUBLISHED' and e.revision=1 and e.exam_on=date '2026-11-24'
     and e.title='Synthetic V104 retrospective assessment' and e.starts_minute=540 and e.ends_minute=600 and e.room is null
     and p.maximum_points=100 and p.grading_scale_id is null
     and m.revision=3 and m.current_version=1 and m.approved_version=1 and m.released_version=1
     and v.mark_status='SCORED' and v.points=77.5 and d.withdrawn_at is null
     and c.revision=1 and w.review_revision=2 and w.approved_version=1 and w.released_version=1 and b.version=1
     and t.template_key='qa-v104-historical' and t.version=1 and t.label='Synthetic V104 captured report'
     and b.snapshot->>'studentName'=s.display_name and b.snapshot->>'classLabel'='QA V101 Receiving Class'
     and b.snapshot->>'termLabel'='Synthetic V104 historical source term' and b.snapshot->>'templateLabel'=t.label
     and b.snapshot->'sections'='[{"kind":"EXAM_RESULTS","heading":"Exam results"},{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"}]'::jsonb
     and b.snapshot->'attendance'='[{"status":"PRESENT","recordedDays":1}]'::jsonb
     and b.snapshot->'exams'=jsonb_build_array(jsonb_build_object('examId',e.id,'markVersion',1,'examTitle',e.title,
          'subjectLabel','Synthetic retained-source subject','status','SCORED','points',77.5,'maximumPoints',100,'gradeLabel',null))
     and h.session_date=date '2026-11-20' and h.status='PRESENT' and h.revision=1
     and a.format_version=1 and a.term_start=date '2026-11-01' and a.term_end=date '2026-12-31'
     and a.digest=sha256(convert_to(concat_ws('|','eduverse.report-card.attendance/v1',c.school_id,c.year_id,c.term_id,
        c.class_id,c.student_id,'2026-11-01','2026-12-31',a.salt)||chr(10)||'2026-11-20:PRESENT:1','UTF8'))
 ), expected_sections(position,section_key,heading) as (
    values(1,'EXAM_RESULTS','Exam results'),(2,'ATTENDANCE_SUMMARY','Attendance')
 ), actual_sections as (
    select s.position,s.section_key,s.heading from report_card_template_section s
      join exact x on (s.school_id,s.template_id)=(x.school_id,x.template_id)
 ), expected as (
   select x.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id
   from exact x cross join r cross join lateral (values
      (r.approver,'exams.session.created',x.exam_id,null::uuid),
      (r.approver,'exams.session.published',x.exam_id,null),
      (r.approver,'exams.marks.policy-created',x.exam_id,null),
      (r.author,'exams.marks.recorded',x.exam_id,x.student_id),
      (r.approver,'exams.marks.approve',x.exam_id,x.student_id),
      (r.publisher,'exams.marks.release',x.exam_id,x.student_id),
      (r.approver,'reports.cards.template.version-created',x.template_id,null),
      (r.author,'reports.cards.draft-version-created',x.card_id,x.student_id),
      (r.approver,'reports.cards.approve',x.card_id,x.student_id),
      (r.publisher,'reports.cards.release',x.card_id,x.student_id)
   ) e(actor_subject,action,resource_id,target_resource_id)
 ), added as (
   select school_id,actor_subject,action,resource_id,target_resource_id
   from audit_event a where not exists(select 1 from public.qa_v104_audits_before b where a.id=b.id)
     and target_subject is null and attendance_session_date is null and attendance_status is null and attendance_revision is null
 )
 select case when
       (select count(*) from exact)=1
   and (select count(*) from exam_session)=1 and (select count(*) from exam_mark_policy)=1
   and (select count(*) from exam_mark)=1 and (select count(*) from exam_mark_version)=1
   and (select count(*) from exam_mark_delivery)=1 and (select count(*) from exam_grading_scale)=0
   and (select count(*) from report_card_template)=1 and (select count(*) from report_card_template_section)=2
   and (select count(*) from school_report_card)=1 and (select count(*) from school_report_card_revision)=1
   and (select count(*) from school_report_card_review)=1 and (select count(*) from school_report_attendance_evidence)=1
   and (select count(*) from public.qa_v104_audits_before)=22 and (select count(*) from audit_event)=32
   and not exists(select * from public.qa_v104_audits_before except all select * from audit_event)
   and not exists((select * from expected except all select * from added)
                union all (select * from added except all select * from expected))
   and not exists((select * from expected_sections except all select * from actual_sections)
                union all (select * from actual_sections except all select * from expected_sections))
   and (select contents from public.qa_v104_before)=public.qa_v104_protected_rows()
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v104_admission_exam_report_continuity_audit() from public,edu_app;
commit;
