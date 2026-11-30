-- Test-only, bounded disposable edu_migrate observer; never initializes authority.
-- Run the unchanged reports-only active v1 owner audit first. Both checkpoints use
-- the same private active-report-boundary and the same fresh native/hosted stack.
begin isolation level repeatable read read only;
with i as (
  select :'phase'::text phase, :'expected_anchor'::text expected_anchor,
    :'school'::uuid school, :'case_id'::uuid case_id, :'learner'::uuid learner,
    :'source_year'::uuid source_year, :'source_class'::uuid source_class,
    :'source_term'::uuid source_term, :'card'::uuid card, :'exam'::uuid exam,
    :'guardian_subject'::text guardian_subject, :'publisher_subject'::text publisher_subject,
    :'school_today'::date local_day, :'replacement_template'::uuid replacement_template
), basis as (
  select i.*, a.subject author, v.subject reviewer, t.id template1, r.snapshot snapshot1,
    c.revision card_revision, w.review_revision, w.approved_version, w.released_version
  from i
  join public.qa_v101_actors a on a.actor='decision'
  join public.qa_v101_actors v on v.actor='registrar'
  join public.qa_v101_actors p on p.actor='finance' and p.subject=i.publisher_subject
  join public.qa_v101_actors g on g.actor='guardian' and g.subject=i.guardian_subject
  join school s on s.id=i.school and s.active and s.timezone='Asia/Kolkata'
  join admission_enrollment en on (en.school_id,en.case_id,en.student_id)=(i.school,i.case_id,i.learner)
  join public_admission_submission sub on (sub.school_id,sub.case_id,sub.applicant_subject)=(i.school,i.case_id,g.subject)
  join student_placement pl on (pl.school_id,pl.year_id,pl.class_id,pl.student_id)=(i.school,i.source_year,i.source_class,i.learner)
  join school_report_card c on (c.school_id,c.id,c.year_id,c.term_id,c.class_id,c.student_id)
    =(i.school,i.card,i.source_year,i.source_term,i.source_class,i.learner)
  join school_report_card_review w on (w.school_id,w.card_id)=(c.school_id,c.id)
  join school_report_card_revision r on (r.school_id,r.card_id,r.version)=(c.school_id,c.id,1)
  join report_card_template t on (t.school_id,t.id)=(r.school_id,r.template_id)
  where current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
    and i.school='ab100000-0000-4000-8000-000000000001'
    and i.source_year='ae010000-0000-4000-8001-000000000001'
    and i.source_class='ae010000-0000-4000-8002-000000000001'
    and i.source_term='ae0b0000-0000-4000-8001-000000000001'
    and (statement_timestamp() at time zone s.timezone)::date=i.local_day
    and t.template_key='qa-active-original-class' and t.version=1 and t.label='Synthetic active-class report'
    and r.snapshot->'attendance'='[]'::jsonb
    and r.snapshot->'sections'='[{"kind":"EXAM_RESULTS","heading":"Exam results"}]'::jsonb
    and jsonb_array_length(r.snapshot->'exams')=1
    and r.snapshot->'exams'->0->>'examId'=i.exam::text
    and (select count(*) from student_placement q where (q.school_id,q.student_id)=(i.school,i.learner))=1
    and not exists(select 1 from student_promotion q where (q.school_id,q.student_id)=(i.school,i.learner))
), replacement as (
  select b.*, d.created_at draft_at
  from basis b
  join school_report_card_revision d on (d.school_id,d.card_id,d.version)=(b.school,b.card,2)
  join report_card_template t on (t.school_id,t.id)=(d.school_id,d.template_id)
  where b.phase='after' and t.id=b.replacement_template and t.template_key='qa-active-original-class'
    and t.version=2 and t.label='Synthetic reviewed replacement report' and t.id<>b.template1
    and isfinite(d.created_at) and (d.created_at at time zone 'Asia/Kolkata')::date=b.local_day
    and d.snapshot=jsonb_set(b.snapshot1,'{templateLabel}',to_jsonb(t.label),false)
    and (select jsonb_agg(jsonb_build_object('position',section.position,'kind',section.section_key,'heading',section.heading)
           order by section.position) from report_card_template_section section
           where (section.school_id,section.template_id)=(b.school,t.id))
        ='[{"position":1,"kind":"EXAM_RESULTS","heading":"Exam results"}]'::jsonb
), delta as (
  select e.* from audit_event e cross join replacement r
  where e.school_id=r.school and (
    (e.resource_id=r.replacement_template and e.action='reports.cards.template.version-created') or
    (e.resource_id=r.card and e.occurred_at>=r.draft_at and e.action in
      ('reports.cards.draft-version-created','reports.cards.approve','reports.cards.release')))
), expected as (
  select r.school,x.subject,x.action,x.resource,x.target
  from replacement r cross join lateral(values
    (r.reviewer,'reports.cards.template.version-created',r.replacement_template,null::uuid),
    (r.author,'reports.cards.draft-version-created',r.card,r.learner),
    (r.reviewer,'reports.cards.approve',r.card,r.learner),
    (r.publisher_subject,'reports.cards.release',r.card,r.learner)
  ) x(subject,action,resource,target)
), observed as (
  select school_id,actor_subject,action,resource_id,target_resource_id from delta
  where target_subject is null and attendance_session_date is null and attendance_status is null and attendance_revision is null
), signal_scope as (
  select r.* from school_report_release_signal r cross join basis b
  where (r.school_id,r.card_id)=(b.school,b.card)
), earlier_audits as (
  select p.* from audit_event p where not exists(select 1 from delta x where x.id=p.id)
), fingerprint as (
  select encode(sha256(convert_to(jsonb_build_object(
    'case', (select to_jsonb(r) from admission_case r where (r.school_id,r.id)=(b.school,b.case_id)),
    'submission', (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from public_admission_submission r
             where (r.school_id,r.case_id)=(b.school,b.case_id)),
    'enrollment', (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from admission_enrollment r
             where (r.school_id,r.case_id)=(b.school,b.case_id)),
    'placement', (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from student_placement r
             where (r.school_id,r.student_id)=(b.school,b.learner)),
    'guardian', (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from guardian_relationship r
             where (r.school_id,r.student_id)=(b.school,b.learner)),
    'exam', (select to_jsonb(r) from exam_session r where (r.school_id,r.id)=(b.school,b.exam)),
    'mark', (select to_jsonb(r) from exam_mark r where (r.school_id,r.exam_id,r.student_id)=(b.school,b.exam,b.learner)),
    'mark-versions', (select jsonb_agg(to_jsonb(r) order by r.version) from exam_mark_version r
             where (r.school_id,r.exam_id,r.student_id)=(b.school,b.exam,b.learner)),
    'mark-delivery', (select jsonb_agg(to_jsonb(r) order by r.mark_version) from exam_mark_delivery r
             where (r.school_id,r.exam_id,r.student_id)=(b.school,b.exam,b.learner)),
    'original-report', (select to_jsonb(r) from school_report_card_revision r where (r.school_id,r.card_id,r.version)=(b.school,b.card,1)),
    'original-template', (select to_jsonb(r) from report_card_template r where (r.school_id,r.id)=(b.school,b.template1)),
    'original-template-sections', (select jsonb_agg(to_jsonb(r) order by r.position) from report_card_template_section r
             where (r.school_id,r.template_id)=(b.school,b.template1)),
    -- V106 records even a paused release as a neutral tombstone; freeze v1, expect exactly one new v2 below.
    'signal-v1', (select to_jsonb(r) from school_report_release_signal r
             where (r.school_id,r.card_id,r.report_version)=(b.school,b.card,1)),
    'signal-recipient', (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from school_report_signal_recipient r
             where (r.school_id,r.card_id)=(b.school,b.card)),
    'audits', (select jsonb_agg(to_jsonb(e) order by e.id) from earlier_audits e)
  )::text,'UTF8')),'hex') anchor
  from basis b
)
select case
  when (select count(*) from basis)=1
    and (select count(*) from earlier_audits)=23
    and (select count(*) from school_report_card)=1
    and not exists(select 1 from signal_scope where opt_in_revision is not null or not isfinite(captured_at))
    and not exists(select 1 from school_report_signal_recipient r cross join basis b
      where (r.school_id,r.card_id)=(b.school,b.card))
    and not exists(select 1 from fee_recorded_payment)
    and not exists(select 1 from fee_recorded_payment_reversal)
  then case
    when (select phase='before' and expected_anchor='none'
      and replacement_template='00000000-0000-0000-0000-000000000000'::uuid
      and (card_revision,review_revision,approved_version,released_version)=(1,2,1,1) from basis)
      and (select count(*) from school_report_card_revision)=1
      and (select array_agg(report_version order by report_version) from signal_scope)=array[1::bigint]
      then 'anchored:'||(select anchor from fingerprint)
    when (select phase='after' and expected_anchor~'^[0-9a-f]{64}$'
      and (card_revision,review_revision,approved_version,released_version)=(2,4,2,2) from basis)
      and (select count(*) from replacement)=1
      and (select count(*) from delta)=4
      and (select count(*) from school_report_card_revision)=2
      and (select array_agg(report_version order by report_version) from signal_scope)=array[1::bigint,2::bigint]
      and (select expected_anchor from basis)=(select anchor from fingerprint)
      and not exists((select * from expected except all select * from observed)
        union all (select * from observed except all select * from expected))
      then 'verified'
    else 'unverified'
  end
  else 'unverified'
end;
commit;
