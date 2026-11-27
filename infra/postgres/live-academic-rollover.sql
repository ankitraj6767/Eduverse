-- Optional V74+ signed read-only academic rollover proof. Fresh local synthetic databases only.
-- Apply after demo-school.sql. Bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject from live-report-card-fixtures.py, in order.
--   EDUVERSE_SMOKE_ACADEMIC_ROLLOVER_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-academic-rollover-live/preview.test.mjs
-- Then select public.qa_v74_rollover_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
create temporary table qa_rollover_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_rollover_roles values
 ('ad740000-0000-4000-8000-000000000001','Synthetic rollover reviewer and module manager', :'registrar_subject',
  array['schools.modules.manage','academics.manage','academics.read','students.read','academic_rollover.preview']),
 ('ad740000-0000-4000-8000-000000000002','Synthetic preview without academic management', :'reviewer_subject',
  array['students.read','academic_rollover.preview']),
 ('ad740000-0000-4000-8000-000000000003','Synthetic preview without learner read', :'publisher_subject',
  array['academics.manage','academic_rollover.preview']),
 ('ad740000-0000-4000-8000-000000000004','Synthetic authorized manual-only operator', :'guardian_subject',
  array['academics.manage','students.read']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_rollover_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,x.permission from qa_rollover_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.permissions) as x(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_rollover_roles f join school_role r on r.id=f.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','Synthetic Source Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000002','Synthetic Target Year','2026-01-01','2026-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000003','Synthetic Later Year','2027-01-01','2027-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad741000-0000-4000-8000-000000000004','Synthetic Foreign Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad742000-0000-4000-8000-000000000001','Synthetic Source Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000002','ad742000-0000-4000-8000-000000000002','Synthetic Target Class','B'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000002','ad742000-0000-4000-8000-000000000003','Synthetic Alternate Target','C'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad742000-0000-4000-8000-000000000004','Synthetic Other Cohort','D'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000003','ad742000-0000-4000-8000-000000000005','Synthetic Later Class','E'),
 ('ab100000-0000-4000-8000-000000000002','ad741000-0000-4000-8000-000000000004','ad742000-0000-4000-8000-000000000006','Synthetic Foreign Class','F');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000001','QA-ROLLOVER-01','Synthetic Ready Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000002','QA-ROLLOVER-02','Synthetic Preplaced Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000003','QA-ROLLOVER-03','Synthetic Conflicting Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000004','QA-ROLLOVER-04','Synthetic Other Cohort Learner'),
 ('ab100000-0000-4000-8000-000000000002','ad743000-0000-4000-8000-000000000005','QA-ROLLOVER-05','Synthetic Foreign Learner');
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000001','ad742000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000002','ad742000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000003','ad742000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000004','ad742000-0000-4000-8000-000000000004'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000002','ad743000-0000-4000-8000-000000000002','ad742000-0000-4000-8000-000000000002'),
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000002','ad743000-0000-4000-8000-000000000003','ad742000-0000-4000-8000-000000000003'),
 ('ab100000-0000-4000-8000-000000000002','ad741000-0000-4000-8000-000000000004','ad743000-0000-4000-8000-000000000005','ad742000-0000-4000-8000-000000000006');
insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad741000-0000-4000-8000-000000000001','ad742000-0000-4000-8000-000000000001','ad743000-0000-4000-8000-000000000001','2025-03-10','PRESENT',1),
 ('ab100000-0000-4000-8000-000000000002','ad741000-0000-4000-8000-000000000004','ad742000-0000-4000-8000-000000000006','ad743000-0000-4000-8000-000000000005','2025-03-10','EXCUSED',1);

-- Owner-only: compare protected records in both synthetic tenants, not just counts.
create function public.qa_v74_rollover_protected() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'attendance',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from class_attendance t) v),
  'report',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from school_report_card t) v),
  'report_review',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from school_report_card_review t) v),
  'report_revisions',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from school_report_card_revision t) v),
  'fee_plan',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from fee_plan t) v),
  'fee_invoice',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from fee_invoice t) v),
  'fee_receipts',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from fee_recorded_payment t) v),
  'fee_reversals',(select jsonb_agg(item order by item) from (select to_jsonb(t) as item from fee_recorded_payment_reversal t) v)
 )
$qa$;
create table public.qa_v74_rollover_baseline as select public.qa_v74_rollover_protected() protected_rows,
 (select jsonb_agg(item order by item) from (select to_jsonb(t) as item from student_placement t) v) placements;
create function public.qa_v74_rollover_audit() returns text language sql stable as $qa$
 with manual as (
   select school_id,student_id,source_year_id,target_year_id,target_class_id from student_promotion
   where school_id='ab100000-0000-4000-8000-000000000001' and student_id='ad743000-0000-4000-8000-000000000001'
     and source_year_id='ad741000-0000-4000-8000-000000000001' and target_year_id='ad741000-0000-4000-8000-000000000002'
     and target_class_id='ad742000-0000-4000-8000-000000000002'
 ), wanted(action) as (values ('academic.student.placed'),('academic.student.promoted'))
 select case when (select protected_rows from public.qa_v74_rollover_baseline)=public.qa_v74_rollover_protected()
   and (select count(*) from manual)=1 and (select count(*) from student_promotion)=1
   and (select count(*) from student_placement p join manual m on (p.school_id,p.student_id,p.year_id,p.class_id)
       =(m.school_id,m.student_id,m.target_year_id,m.target_class_id))=1
   and (select placements from public.qa_v74_rollover_baseline)=
       (select jsonb_agg(item order by item) from (select to_jsonb(p) as item from student_placement p
        where not exists(select 1 from manual m where (p.school_id,p.student_id,p.year_id,p.class_id)
          =(m.school_id,m.student_id,m.target_year_id,m.target_class_id))) remaining)
   and (select count(*) from audit_event)=4
   and (select count(*) from audit_event where action='school.module.academic_rollover.enabled' and school_id=resource_id)=2
   and not exists(select 1 from wanted w where
     (select count(*) from audit_event a join manual m on (a.school_id,a.resource_id,a.target_resource_id)=(m.school_id,m.student_id,m.target_class_id)
        join membership_role mr on (a.school_id,a.actor_subject)=(mr.school_id,mr.subject)
        where mr.role_id='ad740000-0000-4000-8000-000000000004' and a.action=w.action)<>1)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on table public.qa_v74_rollover_baseline from public, edu_app;
revoke all on function public.qa_v74_rollover_protected(), public.qa_v74_rollover_audit() from public, edu_app;
commit;
