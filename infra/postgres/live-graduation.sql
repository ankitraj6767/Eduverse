-- V81+ signed reviewed graduation acceptance; fresh disposable local synthetic DB only.
-- Apply after demo-school.sql; bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject and student_subject from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_GRADUATION_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-graduation-live/reviewed-placement.test.mjs
-- Afterward select public.qa_v81_graduation_audit() as disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_graduation_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_graduation_roles values
 ('ad810000-0000-4000-8000-000000000001','Synthetic Graduation Reader and Academic Operator', :'registrar_subject',
  array['schools.modules.manage','academics.manage','academics.read','students.read','graduation.read']),
 ('ad810000-0000-4000-8000-000000000002','Synthetic Graduation Dual Grant Author', :'reviewer_subject',
  array['students.read','academics.read','graduation.read','graduation.draft','graduation.release']),
 ('ad810000-0000-4000-8000-000000000003','Synthetic Graduation Independent Settler', :'publisher_subject',
  array['students.read','academics.read','graduation.read','graduation.release']);
insert into school_role(school_id,id,label)
select m.school_id,r.role_id,r.label from qa_graduation_roles r join school_membership m on m.subject=r.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_graduation_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_graduation_roles f on r.id=f.role_id;

insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8001-000000000001','QA-GRAD-01','Synthetic Graduation Subject One'),
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8001-000000000002','QA-GRAD-02','Synthetic Graduation Subject Two'),
 ('ab100000-0000-4000-8000-000000000002','ad810000-0000-4000-8001-000000000003','QA-GRAD-03','Synthetic Graduation Foreign Subject');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8001-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8001-000000000001', :'guardian_subject');

with calendar as (
 select (clock_timestamp() at time zone 'Asia/Kolkata')::date cedar_day,
        (clock_timestamp() at time zone 'Europe/London')::date willow_day
)
insert into academic_year(school_id,id,label,starts_on,ends_on)
select 'ab100000-0000-4000-8000-000000000001'::uuid,'ad810000-0000-4000-8002-000000000001'::uuid,'QA Reviewed Year',cedar_day-20,cedar_day+20 from calendar
union all select 'ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000002','QA Next Year',cedar_day+21,cedar_day+60 from calendar
union all select 'ab100000-0000-4000-8000-000000000002','ad810000-0000-4000-8002-000000000003','QA Foreign Year',willow_day-20,willow_day+20 from calendar;
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000001','ad810000-0000-4000-8003-000000000001','QA Reviewed Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000002','ad810000-0000-4000-8003-000000000002','QA Next Class','B'),
 ('ab100000-0000-4000-8000-000000000002','ad810000-0000-4000-8002-000000000003','ad810000-0000-4000-8003-000000000003','QA Foreign Class','C'),
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000001','ad810000-0000-4000-8003-000000000004','QA Alternative Class','D');
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000001','ad810000-0000-4000-8001-000000000001','ad810000-0000-4000-8003-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad810000-0000-4000-8002-000000000001','ad810000-0000-4000-8001-000000000002','ad810000-0000-4000-8003-000000000001'),
 ('ab100000-0000-4000-8000-000000000002','ad810000-0000-4000-8002-000000000003','ad810000-0000-4000-8001-000000000003','ad810000-0000-4000-8003-000000000003');
insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision)
select school_id,id,'ad810000-0000-4000-8003-000000000001',starts_on+1,'ad810000-0000-4000-8001-000000000001','PRESENT',1
from academic_year where id='ad810000-0000-4000-8002-000000000001';

-- Distinguish two genuine author/publisher actors, one terminal release, one
-- untouched rejected draft and exact placements/attendance remaining independent.
create function public.qa_v81_graduation_audit() returns text language sql stable as $qa$
 with cedar as (
  select 'ab100000-0000-4000-8000-000000000001'::uuid school,
         'ad810000-0000-4000-8002-000000000001'::uuid source_year,'ad810000-0000-4000-8003-000000000001'::uuid source_class,
         'ad810000-0000-4000-8002-000000000002'::uuid target_year,'ad810000-0000-4000-8003-000000000002'::uuid target_class
 ), scenarios(student,state,revision) as (
  values ('ad810000-0000-4000-8001-000000000001'::uuid,'RELEASED',2),
         ('ad810000-0000-4000-8001-000000000002'::uuid,'DRAFT',1)
 ), exact as (
  select r.* from school_graduation_record r join scenarios s on (r.student_id,r.state,r.revision)=(s.student,s.state,s.revision)
   join cedar c on (r.school_id,r.academic_year_id,r.class_id)=(c.school,c.source_year,c.source_class)
   join membership_role author on (r.school_id,r.author_subject)=(author.school_id,author.subject)
      and author.role_id='ad810000-0000-4000-8000-000000000002'
   left join membership_role settler on (r.school_id,r.settled_by)=(settler.school_id,settler.subject)
      and settler.role_id='ad810000-0000-4000-8000-000000000003'
   where (r.academic_year_label,r.class_label,r.section,r.drafted_timezone)=('QA Reviewed Year','QA Reviewed Class','A','Asia/Kolkata')
    and (r.state='DRAFT' or (settler.subject is not null and r.settled_timezone='Asia/Kolkata' and r.released_on>=r.drafted_on))
 ), expected_place(school,student,year,class) as (
   select c.school,s.student,c.source_year,c.source_class from scenarios s cross join cedar c
   union all select c.school,s.student,c.target_year,c.target_class from scenarios s cross join cedar c
   union all select 'ab100000-0000-4000-8000-000000000002','ad810000-0000-4000-8001-000000000003',
                    'ad810000-0000-4000-8002-000000000003','ad810000-0000-4000-8003-000000000003'
 )
 select case when (select count(*) from school_graduation_record)=2 and (select count(*) from exact)=2
   and (select count(*) from audit_event where action like 'graduation.%')=3
   and not exists (select 1 from exact e where (select count(*) from audit_event a
      where (a.school_id,a.actor_subject,a.resource_id,a.occurred_at)=(e.school_id,e.author_subject,e.id,e.drafted_at)
        and a.action='graduation.record.drafted' and a.target_resource_id is null)<>1)
   and (select count(*) from audit_event a join exact e
        on (a.school_id,a.actor_subject,a.resource_id,a.occurred_at)=(e.school_id,e.settled_by,e.id,e.settled_at)
      where a.action='graduation.record.released' and e.state='RELEASED' and a.target_resource_id is null)=1
   and (select count(*) from student_placement)=5
   and not exists(select 1 from expected_place e where not exists
       (select 1 from student_placement p where (p.school_id,p.student_id,p.year_id,p.class_id)=(e.school,e.student,e.year,e.class)))
   and (select count(*) from student_promotion)=2
   and (select count(*) from student_promotion p join exact e on (p.school_id,p.student_id,p.source_year_id)=(e.school_id,e.student_id,e.academic_year_id)
       join cedar c on (p.target_year_id,p.target_class_id)=(c.target_year,c.target_class)
       where (e.state='RELEASED' and p.promoted_at>=e.settled_at) or (e.state='DRAFT' and p.promoted_at>=e.drafted_at))=2
   and (select count(*) from class_attendance)=1
   and (select count(*) from class_attendance a join academic_year y on (a.school_id,a.year_id)=(y.school_id,y.id)
       join exact e on (a.school_id,a.student_id,a.year_id,a.class_id)=(e.school_id,e.student_id,e.academic_year_id,e.class_id)
       where e.state='RELEASED' and a.status='PRESENT' and a.revision=1 and a.session_date=y.starts_on+1)=1
   and (select count(*) from student_account)=1 and (select count(*) from guardian_relationship)=1
   and not has_table_privilege('edu_app','school_graduation_record','DELETE')
   and not has_column_privilege('edu_app','school_graduation_record','class_id','UPDATE')
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v81_graduation_audit() from public, edu_app;
commit;
