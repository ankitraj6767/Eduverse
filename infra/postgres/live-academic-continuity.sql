-- Optional signed academic continuity. Use fresh disposable local synthetic stacks only.
-- Apply after demo-school.sql. Bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject from scripts/lib/live-report-card-fixtures.py, in order.
--   EDUVERSE_SMOKE_ACADEMIC_CONTINUITY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-academic-continuity-live/continuity.test.mjs
-- Then select public.qa_academic_continuity_audit() as the disposable migration owner. Expect 'unchanged'.
-- Only independent schools/classes, roles and links are seeded, not Cedar placement, marks or reports.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'guardian_subject');
create temporary table qa_academic_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_academic_roles values
 ('ad100000-0000-4000-8000-000000000001','Synthetic academic preparation', :'registrar_subject',
   array['academics.manage','academics.read','attendance.manage','attendance.read','attendance.corrections.request',
     'attendance.corrections.decide','exams.read','exams.manage','exams.marks.enter','reports.cards.template',
     'reports.cards.draft','schools.modules.manage','students.guardians.manage']),
 ('ad100000-0000-4000-8000-000000000002','Synthetic independent academic reviewer', :'reviewer_subject',
   array['attendance.corrections.decide','exams.marks.approve','reports.cards.approve']),
 ('ad100000-0000-4000-8000-000000000003','Synthetic independent academic publisher', :'publisher_subject',
   array['exams.marks.publish','reports.cards.publish']);
insert into school_role(school_id,id,label)
select 'ab100000-0000-4000-8000-000000000001',role_id,label from qa_academic_roles;
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001',f.role_id,x.permission from qa_academic_roles f
cross join lateral unnest(f.permissions) as x(permission);
insert into membership_role(school_id,subject,role_id)
select 'ab100000-0000-4000-8000-000000000001',subject,role_id from qa_academic_roles;
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad110000-0000-4000-8000-000000000001','QA-CONTINUITY-01','Synthetic Lifecycle Student'),
 ('ab100000-0000-4000-8000-000000000001','ad110000-0000-4000-8000-000000000002','QA-CONTINUITY-02','Synthetic Unlinked Student'),
 ('ab100000-0000-4000-8000-000000000002','ad110000-0000-4000-8000-000000000003','QA-CONTINUITY-03','Synthetic Foreign Student');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','QA Historical Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000002','QA Successor Year','2026-01-01','2026-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad120000-0000-4000-8000-000000000003','QA Foreign Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad130000-0000-4000-8000-000000000001','QA Source Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000002','ad130000-0000-4000-8000-000000000002','QA Successor Class','B'),
 ('ab100000-0000-4000-8000-000000000002','ad120000-0000-4000-8000-000000000003','ad130000-0000-4000-8000-000000000003','QA Foreign Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad130000-0000-4000-8000-000000000004','QA Unassigned Class','C');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad140000-0000-4000-8000-000000000001','QA Historical Term','2025-01-01','2025-06-30'),
 ('ab100000-0000-4000-8000-000000000002','ad120000-0000-4000-8000-000000000003','ad140000-0000-4000-8000-000000000002','QA Foreign Term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad150000-0000-4000-8000-000000000001','QA-MATH','QA Mathematics');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad130000-0000-4000-8000-000000000001', :'reviewer_subject',false),
 ('ab100000-0000-4000-8000-000000000001','ad120000-0000-4000-8000-000000000001','ad130000-0000-4000-8000-000000000001', :'publisher_subject',false);
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad110000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad110000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002','ad110000-0000-4000-8000-000000000003', :'guardian_subject');
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000002','ad120000-0000-4000-8000-000000000003','ad110000-0000-4000-8000-000000000003','ad130000-0000-4000-8000-000000000003');
insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values
 ('ab100000-0000-4000-8000-000000000002','ad120000-0000-4000-8000-000000000003','ad130000-0000-4000-8000-000000000003','2025-03-04','ad110000-0000-4000-8000-000000000003','EXCUSED',1);

create function public.qa_academic_continuity_audit() returns text language sql stable as $qa$
 with scoped as (
   select 'ab100000-0000-4000-8000-000000000001'::uuid school,'ad110000-0000-4000-8000-000000000001'::uuid learner,
      'ad120000-0000-4000-8000-000000000001'::uuid source_year,'ad130000-0000-4000-8000-000000000001'::uuid source_class,
      'ad120000-0000-4000-8000-000000000002'::uuid next_year,'ad130000-0000-4000-8000-000000000002'::uuid next_class
 ), snapshots as (
   select r.version,r.snapshot from school_report_card c join scoped s on (c.school_id,c.student_id,c.year_id,c.class_id)
        =(s.school,s.learner,s.source_year,s.source_class)
   join school_report_card_review v on (v.school_id,v.card_id)=(c.school_id,c.id) and v.review_revision=4 and v.released_version=2
   join school_report_card_revision r on (r.school_id,r.card_id)=(c.school_id,c.id)
 ), actions as (
   select action,count(*) n from audit_event a join scoped s on a.school_id=s.school
   where (a.resource_id=s.learner or a.target_resource_id=s.learner) and action in
       ('academic.student.placed','academic.student.promoted','academic.attendance.marked','academic.attendance.correction-requested',
        'academic.attendance.correction-approved','academic.attendance.correction-applied','exams.marks.recorded','exams.marks.approve',
        'exams.marks.release','reports.cards.draft-version-created','reports.cards.approve','reports.cards.release')
   group by action
 )
 select case when (select count(*) from snapshots)=2
   and exists(select 1 from snapshots where version=1 and snapshot @> '{"exams":[{"markVersion":1,"points":77.5}],"attendance":[{"status":"PRESENT","recordedDays":1}]}'::jsonb)
   and exists(select 1 from snapshots where version=2 and snapshot @> '{"exams":[{"markVersion":2,"points":83}],"attendance":[{"status":"LATE","recordedDays":1}]}'::jsonb)
   and (select count(*) from student_placement p join scoped s on (p.school_id,p.student_id)=(s.school,s.learner)
      where (p.year_id,p.class_id) in ((s.source_year,s.source_class),(s.next_year,s.next_class)))=2
   and (select count(*) from student_promotion p join scoped s on (p.school_id,p.student_id,p.source_year_id,p.target_year_id,p.target_class_id)
      =(s.school,s.learner,s.source_year,s.next_year,s.next_class))=1
   and (select count(*) from attendance_correction c join scoped s on (c.school_id,c.student_id,c.year_id,c.class_id)
      =(s.school,s.learner,s.source_year,s.source_class)
      where c.state='APPROVED' and c.original_revision=1 and c.original_status='PRESENT' and c.requested_status='LATE'
        and c.request_subject<>c.decision_subject)=1
   and (select count(*) from exam_mark_delivery d join scoped s on (d.school_id,d.student_id)=(s.school,s.learner)
      where d.mark_version in (1,2) and d.withdrawn_at is null)=2
   and (select count(*) from actions)=12
   and not exists(select 1 from actions where n<>case
     when action='academic.student.placed' or action like 'exams.marks.%' or action like 'reports.cards.%' then 2 else 1 end)
   and exists(select 1 from class_attendance where school_id='ab100000-0000-4000-8000-000000000002'
       and student_id='ad110000-0000-4000-8000-000000000003' and status='EXCUSED' and revision=1)
   and not exists(select 1 from audit_event where school_id='ab100000-0000-4000-8000-000000000002')
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_academic_continuity_audit() from public, edu_app;
commit;
