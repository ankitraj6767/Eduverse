-- Disposable owner only. Values come from the validated signed test selector
-- and the independently captured post-V101/pre-report audit digest.
-- Exact signed original-class learner homework, attendance and report
-- before first promotion. No grade, intervention or provider is asserted.
-- It does not perform promotion or claim any receipt, attendance or delivery.
begin isolation level repeatable read read only;
with chosen as (
  select :'school'::uuid school, :'case_id'::uuid case_id, :'learner'::uuid learner,
         :'source_year'::uuid source_year, :'source_class'::uuid source_class,
         :'source_term'::uuid source_term, :'card'::uuid card, :'report_version'::bigint report_version,
         :'exam'::uuid exam, :'mark_version'::bigint mark_version,
         :'guardian_subject'::text guardian_subject, :'publisher_subject'::text publisher_subject,
         :'school_today'::date local_day, :'time_zone'::text zone, :'prior_audit_digest'::text prior_audit_digest
), actors as (
  select (select subject from public.qa_v101_actors where actor='registrar') approver,
         (select subject from public.qa_v101_actors where actor='decision') author,
         (select subject from public.qa_v101_actors where actor='finance') publisher,
         (select subject from public.qa_v101_actors where actor='guardian') guardian
), actual as (
  select i.*,r.approver,r.author,r.publisher,t.id template_id,
    correction.id correction_id,correction.created_at request_at,correction.decided_at decision_at,
    ev.captured_at attendance_capture_at,sp.placed_at original_placed_at,
    hb.learner_subject homework_learner,inv.id homework_invite,h.id homework_id,inv.redeemed_at homework_redeemed_at,
    inv.expires_at homework_invite_expires,ans.submitted_at homework_submitted_at,
    release_event.occurred_at original_released_at
  from chosen i cross join actors r
  join school s on s.id=i.school and s.active and s.timezone=i.zone
  join admission_case a on (a.school_id,a.id)=(i.school,i.case_id)
  join public_admission_submission sub on (sub.school_id,sub.case_id,sub.applicant_subject)=(a.school_id,a.id,r.guardian)
  join admission_enrollment en on (en.school_id,en.case_id,en.student_id)=(a.school_id,a.id,i.learner)
  join student learner on (learner.school_id,learner.id)=(en.school_id,en.student_id)
  join student_placement sp on (sp.school_id,sp.student_id,sp.year_id,sp.class_id)=(i.school,i.learner,i.source_year,i.source_class)
  join academic_year yr on (yr.school_id,yr.id)=(sp.school_id,sp.year_id)
  join academic_term tr on (tr.school_id,tr.year_id,tr.id)=(yr.school_id,yr.id,i.source_term)
  join guardian_relationship gr on (gr.school_id,gr.student_id,gr.subject)=(i.school,i.learner,r.guardian)
      and gr.revoked_at is null and isfinite(gr.verified_at)
  join school_membership gm on (gm.school_id,gm.subject)=(gr.school_id,gr.subject) and gm.active
  join exam_session ex on (ex.school_id,ex.year_id,ex.term_id,ex.class_id,ex.id)=(i.school,i.source_year,i.source_term,i.source_class,i.exam)
  join exam_mark_policy pol on (pol.school_id,pol.exam_id)=(ex.school_id,ex.id)
  join exam_mark m on (m.school_id,m.exam_id,m.student_id)=(ex.school_id,ex.id,i.learner)
  join exam_mark_version mv on (mv.school_id,mv.exam_id,mv.student_id,mv.version)=(m.school_id,m.exam_id,m.student_id,m.released_version)
  join exam_mark_delivery md on (md.school_id,md.exam_id,md.student_id,md.mark_version)=(mv.school_id,mv.exam_id,mv.student_id,mv.version)
  join school_report_card c on (c.school_id,c.student_id,c.year_id,c.term_id,c.class_id,c.id)
      =(i.school,i.learner,i.source_year,i.source_term,i.source_class,i.card)
  join school_report_card_review w on (w.school_id,w.card_id)=(c.school_id,c.id)
  join school_report_card_revision b on (b.school_id,b.card_id,b.version)=(c.school_id,c.id,w.released_version)
  join report_card_template t on (t.school_id,t.id)=(b.school_id,b.template_id)
  join class_attendance attendance on (attendance.school_id,attendance.year_id,attendance.class_id,attendance.student_id,attendance.session_date)
      =(sp.school_id,sp.year_id,sp.class_id,sp.student_id,i.local_day)
  join attendance_correction correction on (correction.school_id,correction.year_id,correction.class_id,
       correction.student_id,correction.session_date)=(attendance.school_id,attendance.year_id,attendance.class_id,attendance.student_id,attendance.session_date)
  join school_report_attendance_evidence ev on (ev.school_id,ev.card_id,ev.report_version)=(b.school_id,b.card_id,b.version)
  join public.qa_active_homework_basis hb on (hb.school,hb.case_id,hb.learner,hb.source_year,hb.source_class,
       hb.source_term,hb.school_day,hb.registrar,hb.teacher)=(i.school,i.case_id,i.learner,i.source_year,
       i.source_class,i.source_term,i.local_day,r.approver,r.author)
  join school_member_invite inv on (inv.school_id,inv.student_account_student_id,inv.redeemed_subject)
      =(hb.school,hb.learner,hb.learner_subject) and inv.revoked_at is null
      and inv.guardian_student_id is null and inv.bootstrap_owner_role_id is null
      and inv.email ~ '^synthetic-v103-learner-[a-f0-9]{12}@example[.]test$' and inv.token_hash ~ '^[a-f0-9]{64}$'
      and isfinite(inv.redeemed_at) and isfinite(inv.expires_at) and inv.redeemed_at<inv.expires_at
  join school_membership hm on (hm.school_id,hm.subject)=(hb.school,hb.learner_subject) and hm.active
  join student_account own on (own.school_id,own.student_id,own.subject)=(hb.school,hb.learner,hb.learner_subject)
      and own.revoked_at is null and own.linked_at=inv.redeemed_at
  join class_homework h on (h.school_id,h.year_id,h.class_id,h.term_id,h.subject_id)
      =(hb.school,hb.source_year,hb.source_class,hb.source_term,hb.subject_id)
      and h.published and h.revision=1 and h.due_on=i.local_day
      and h.title='Synthetic active-class homework' and h.instructions='Synthetic original active-class exercise.'
  join homework_submission ans on (ans.school_id,ans.homework_id,ans.student_id)=(hb.school,h.id,hb.learner)
      and ans.revision=1 and ans.answer='Synthetic active-class learner answer.' and isfinite(ans.submitted_at)
  join audit_event release_event on (release_event.school_id,release_event.action,release_event.resource_id,
        release_event.target_resource_id,release_event.actor_subject)=(c.school_id,'reports.cards.release',c.id,c.student_id,r.publisher)
  where current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
    and i.school='ab100000-0000-4000-8000-000000000001'
    and i.source_year='ae010000-0000-4000-8001-000000000001'
    and i.source_class='ae010000-0000-4000-8002-000000000001'
    and i.source_term='ae0b0000-0000-4000-8001-000000000001'
    and i.zone='Asia/Kolkata' and i.report_version=1 and i.mark_version=1
    and i.guardian_subject=r.guardian and i.publisher_subject=r.publisher
    and (select count(distinct actor) from unnest(array[r.author,r.approver,r.publisher,r.guardian]) actor)=4
    and a.stage_key='admitted' and a.revision=2 and learner.student_number='QA-V101-NEW-LEARNER'
    and sub.form_id='ae010000-0000-4000-8007-000000000001'
    and (statement_timestamp() at time zone s.timezone)::date=i.local_day
    and i.local_day between yr.starts_on and yr.ends_on
    and tr.starts_on=i.local_day and tr.ends_on=i.local_day
    and not exists(select from membership_role grant_row where grant_row.subject=hb.learner_subject)
    and (select count(*) from school_membership m where m.subject=hb.learner_subject)=1
    and sp.placed_at<inv.redeemed_at and inv.redeemed_at<ans.submitted_at
    and ans.submitted_at<ev.captured_at
    and isfinite(release_event.occurred_at) and gr.verified_at<=release_event.occurred_at
    and sp.placed_at<=release_event.occurred_at
    and (release_event.occurred_at at time zone s.timezone)::date=i.local_day
    and ex.subject_id='ae0b0000-0000-4000-8002-000000000001'
    and ex.exam_on=i.local_day and ex.title='Synthetic active-class assessment'
    and ex.starts_minute=540 and ex.ends_minute=600 and ex.state='PUBLISHED' and ex.revision=1
    and pol.maximum_points=100 and pol.grading_scale_id is null
    and m.revision=3 and m.current_version=1 and m.approved_version=1 and m.released_version=1
    and mv.mark_status='SCORED' and mv.points=77.5 and md.withdrawn_at is null
    and c.revision=1 and w.review_revision=2 and w.approved_version=1 and w.released_version=1
    and t.template_key='qa-active-original-class' and t.version=1 and t.label='Synthetic active-class report'
    and b.snapshot->>'studentName'=learner.display_name
    and b.snapshot->>'classLabel'='QA V101 Receiving Class' and b.snapshot->>'section'='A'
    and b.snapshot->>'termLabel'='Synthetic active source term' and b.snapshot->>'templateLabel'=t.label
    and b.snapshot->'sections'='[{"kind":"EXAM_RESULTS","heading":"Exam results"},{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"}]'::jsonb
    and b.snapshot->'attendance'='[{"status":"PRESENT","recordedDays":1}]'::jsonb
    and attendance.status='PRESENT' and attendance.revision=2
    and correction.original_status='ABSENT' and correction.original_revision=1 and correction.requested_status='PRESENT'
    and correction.state='APPROVED' and correction.revision=1
    and correction.request_subject=r.author and correction.decision_subject=r.approver
    and correction.reason='Synthetic same-day attendance correction'
    and correction.decision_reason='Reviewed original active-class attendance'
    and isfinite(correction.created_at) and isfinite(correction.decided_at) and isfinite(ev.captured_at)
    and correction.created_at<correction.decided_at and correction.decided_at<ev.captured_at
    and ev.captured_at<=release_event.occurred_at
    and ev.format_version=1 and ev.term_start=i.local_day and ev.term_end=i.local_day
    and ev.digest=sha256(convert_to(concat_ws('|','eduverse.report-card.attendance/v1',c.school_id,c.year_id,c.term_id,
       c.class_id,c.student_id,to_char(i.local_day,'YYYY-MM-DD'),to_char(i.local_day,'YYYY-MM-DD'),ev.salt)
       || chr(10) || to_char(i.local_day,'YYYY-MM-DD') || ':PRESENT:2','UTF8'))
    and b.snapshot->'exams'=jsonb_build_array(jsonb_build_object(
      'examId',ex.id,'markVersion',1,'examTitle',ex.title,'subjectLabel','Synthetic active-source subject',
      'status','SCORED','points',77.5,'maximumPoints',100,'gradeLabel',null))
    and (select count(*) from student_placement other where (other.school_id,other.student_id)=(i.school,i.learner))=1
    and not exists(select 1 from student_promotion other where (other.school_id,other.student_id)=(i.school,i.learner))
), expected as (
  select a.school,e.actor_subject,e.action,e.resource_id,e.target_resource_id
  from actual a cross join lateral (values
    (a.approver,'exams.session.created',a.exam,null::uuid),
    (a.approver,'exams.session.published',a.exam,null),
    (a.approver,'exams.marks.policy-created',a.exam,null),
    (a.author,'exams.marks.recorded',a.exam,a.learner),
    (a.approver,'exams.marks.approve',a.exam,a.learner),
    (a.publisher,'exams.marks.release',a.exam,a.learner),
    (a.approver,'reports.cards.template.version-created',a.template_id,null),
    (a.author,'reports.cards.draft-version-created',a.card,a.learner),
    (a.approver,'reports.cards.approve',a.card,a.learner),
    (a.publisher,'reports.cards.release',a.card,a.learner)
  ) e(actor_subject,action,resource_id,target_resource_id)
), observed as (
  select e.* from audit_event e cross join actual a where e.resource_id in(a.exam,a.card,a.template_id)
), observed_roles as (
  select school_id,actor_subject,action,resource_id,target_resource_id from observed
  where target_subject is null and attendance_session_date is null and attendance_status is null and attendance_revision is null
), expected_attendance as (
  select a.school, a.local_day, a.original_placed_at, row.*
  from actual a cross join lateral (values
    (a.author,'academic.attendance.marked',a.learner,a.source_class,a.local_day,'ABSENT',1::bigint,
        null::timestamptz,a.request_at),
    (a.author,'academic.attendance.correction-requested',a.correction_id,a.learner,null::date,null,null,
        a.request_at,null::timestamptz),
    (a.approver,'academic.attendance.correction-applied',a.learner,a.source_class,a.local_day,'PRESENT',2,
        a.decision_at,null::timestamptz),
    (a.approver,'academic.attendance.correction-approved',a.correction_id,a.learner,null,null,null,
        a.decision_at,null::timestamptz)
  ) row(actor_subject,action,resource_id,target_resource_id,session_date,status,revision,exact_at,before_at)
), observed_attendance as (
  select e.*
  from audit_event e join expected_attendance a
    on (e.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id)
       =(a.school,a.actor_subject,a.action,a.resource_id,a.target_resource_id)
  where e.target_subject is null and isfinite(e.occurred_at)
    and (e.occurred_at at time zone 'Asia/Kolkata')::date=a.local_day
    and e.attendance_session_date is not distinct from a.session_date
    and e.attendance_status is not distinct from a.status
    and e.attendance_revision is not distinct from a.revision
    and (a.exact_at is null or e.occurred_at=a.exact_at)
    and (a.before_at is null or (e.occurred_at<a.before_at and e.occurred_at>=a.original_placed_at))
), expected_homework as (
  select a.school,hw.*
  from actual a cross join lateral (values
    (a.approver,'school.student-account.invite-issued',a.homework_invite,null::uuid,null::text),
    (a.homework_learner,'school.student-account.linked',a.learner,null,a.homework_learner),
    (a.homework_learner,'school.invite.redeemed',a.homework_invite,null,a.homework_learner),
    (a.author,'academic.homework.created',a.homework_id,a.source_class,null),
    (a.author,'academic.homework.published',a.homework_id,a.source_class,null),
    (a.homework_learner,'academic.homework.submitted',a.homework_id,a.learner,null)
  ) hw(actor_subject,action,resource_id,target_resource_id,target_subject)
), observed_homework as (
  select e.*
  from audit_event e join expected_homework h on (e.school_id,e.actor_subject,e.action,e.resource_id)
    =(h.school,h.actor_subject,h.action,h.resource_id)
  where e.target_resource_id is not distinct from h.target_resource_id
    and e.target_subject is not distinct from h.target_subject
    and isfinite(e.occurred_at)
    and e.attendance_session_date is null and e.attendance_status is null and e.attendance_revision is null
), homework_order as (
  select e.school_id,
      min(e.occurred_at) filter(where e.action='school.student-account.invite-issued') issued_at,
      min(e.occurred_at) filter(where e.action='school.student-account.linked') linked_at,
      min(e.occurred_at) filter(where e.action='school.invite.redeemed') redeemed_at,
      min(e.occurred_at) filter(where e.action='academic.homework.created') created_at,
      min(e.occurred_at) filter(where e.action='academic.homework.published') published_at,
      min(e.occurred_at) filter(where e.action='academic.homework.submitted') submitted_at
  from observed_homework e group by e.school_id
), prior as (
  select e.* from audit_event e
  where not exists(select 1 from observed n where n.id=e.id)
    and not exists(select 1 from observed_attendance n where n.id=e.id)
    and not exists(select 1 from observed_homework n where n.id=e.id)
)
select case when
  (select count(*) from actual)=1
  and (select count(*) from observed)=10
  and (select count(*) from observed_homework)=6
  and (select count(distinct action) from observed_homework)=6
  and (select count(*) from school_member_invite)=2
  and (select count(*) from student_account)=1
  and (select count(*) from class_homework)=1
  and (select count(*) from homework_submission)=1
  and not exists(select from homework_feedback)
  and exists(select from actual a join homework_order h on h.school_id=a.school
      join observed d on (d.school_id,d.action,d.resource_id,d.target_resource_id)
          =(a.school,'reports.cards.draft-version-created',a.card,a.learner)
      where a.original_placed_at<h.issued_at and h.issued_at<h.redeemed_at
        and h.linked_at=h.redeemed_at and h.redeemed_at=a.homework_redeemed_at
        and h.created_at<h.published_at and h.published_at<h.submitted_at
        and h.submitted_at=a.homework_submitted_at and h.submitted_at<d.occurred_at
        and h.submitted_at<a.original_released_at
        and (h.submitted_at at time zone a.zone)::date=a.local_day)
  and (select count(*) from observed_attendance)=4
  and (select count(distinct action) from observed_attendance)=4
  and (select count(*) from class_attendance)=1
  and (select count(*) from attendance_correction)=1
  and (select count(*) from school_report_attendance_evidence)=1
  and not exists(select from reviewed_attendance_receipt)
  and (select count(*) from prior)=13
  and (select prior_audit_digest from actual)=
      (select encode(sha256(convert_to(jsonb_agg(to_jsonb(p) order by id)::text,'UTF8')),'hex') from prior p)
  and not exists((select * from expected except all select * from observed_roles)
        union all (select * from observed_roles except all select * from expected))
  and (select count(*) from exam_session)=1
  and (select count(*) from exam_mark_version)=1
  and (select count(*) from school_report_card_revision)=1
  and not exists(select 1 from fee_recorded_payment)
  and not exists(select 1 from fee_recorded_payment_reversal)
  then 'validated' else 'unverified' end;
commit;
