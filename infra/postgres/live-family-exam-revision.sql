-- Optional genuine synthetic family result fixture; only after demo-school.sql in a fresh disposable DB.
-- Five existing explicitly verified live-report-card-fixtures.py subjects; no mark, review or delivery is seeded.
begin;
create table public.qa_exam_revision_actor(role_name text primary key,subject text not null unique);
insert into public.qa_exam_revision_actor values
 ('reviewer',(:'registrar_subject')::uuid::text),('teacher',(:'reviewer_subject')::uuid::text),
 ('publisher',(:'publisher_subject')::uuid::text),('guardian',(:'guardian_subject')::uuid::text),
 ('learner',(:'student_subject')::uuid::text);
revoke all on public.qa_exam_revision_actor from public,edu_app;

insert into school_membership(school_id,subject)
select 'ab100000-0000-4000-8000-000000000001',subject
from public.qa_exam_revision_actor where role_name<>'reviewer';
insert into school_membership(school_id,subject)
select 'ab100000-0000-4000-8000-000000000002',subject
from public.qa_exam_revision_actor where role_name='guardian';

create temp table qa_exam_roles(role_name text primary key,id uuid,label text,permissions text[]) on commit drop;
insert into pg_temp.qa_exam_roles values
 ('reviewer','afa10000-0000-4000-8000-000000000001','Synthetic exam reviewer',array['exams.manage','exams.marks.approve']),
 ('teacher','afa10000-0000-4000-8000-000000000002','Synthetic scoped exam teacher',array['exams.marks.enter']),
 ('publisher','afa10000-0000-4000-8000-000000000003','Synthetic scoped exam publisher',array['exams.marks.publish']);
insert into school_role(school_id,id,label)
select 'ab100000-0000-4000-8000-000000000001',id,label from pg_temp.qa_exam_roles;
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001',id,permission
from pg_temp.qa_exam_roles cross join lateral unnest(permissions) permission;
insert into membership_role(school_id,subject,role_id)
select 'ab100000-0000-4000-8000-000000000001',a.subject,r.id
from pg_temp.qa_exam_roles r join public.qa_exam_revision_actor a using(role_name);

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001','Synthetic exam year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001','afa10000-0000-4000-8002-000000000001','Synthetic exam class','A');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001','afa10000-0000-4000-8003-000000000001','Synthetic exam term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001','afa10000-0000-4000-8004-000000000001','QA-EXAM','Synthetic exam subject');
insert into exam_session(school_id,year_id,class_id,term_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001','afa10000-0000-4000-8002-000000000001',
  'afa10000-0000-4000-8003-000000000001','afa10000-0000-4000-8004-000000000001','afa10000-0000-4000-8005-000000000001',
  'Synthetic exact examination','2025-03-04',540,600,'PUBLISHED',1);
insert into exam_mark_policy(school_id,exam_id,maximum_points) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8005-000000000001',100);
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8006-000000000001','QEXAM-01','Synthetic linked learner'),
 ('ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8006-000000000002','QEXAM-02','Synthetic unlinked peer');
insert into student_placement(school_id,year_id,student_id,class_id)
select school_id,'afa10000-0000-4000-8001-000000000001',id,'afa10000-0000-4000-8002-000000000001'
from student where id in ('afa10000-0000-4000-8006-000000000001','afa10000-0000-4000-8006-000000000002');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
select 'ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8001-000000000001',
 'afa10000-0000-4000-8002-000000000001',subject,false
from public.qa_exam_revision_actor where role_name in ('teacher','publisher');
insert into guardian_relationship(school_id,student_id,subject)
select 'ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8006-000000000001',subject
from public.qa_exam_revision_actor where role_name='guardian';
insert into student_account(school_id,student_id,subject)
select 'ab100000-0000-4000-8000-000000000001','afa10000-0000-4000-8006-000000000001',subject
from public.qa_exam_revision_actor where role_name='learner';

create function public.qa_exam_revision_protected() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
 'exam',(select jsonb_agg(to_jsonb(x) order by school_id,id) from exam_session x),
 'policy',(select jsonb_agg(to_jsonb(x) order by school_id,exam_id) from exam_mark_policy x),
 'roles',(select jsonb_agg(to_jsonb(x) order by school_id,id) from school_role x),
 'role_permissions',(select jsonb_agg(to_jsonb(x) order by school_id,role_id,permission) from role_permission x),
 'role_members',(select jsonb_agg(to_jsonb(x) order by school_id,subject,role_id) from membership_role x),
 'class_staff',(select jsonb_agg(to_jsonb(x) order by school_id,year_id,class_id,subject) from class_staff x),
 'placements',(select jsonb_agg(to_jsonb(x) order by school_id,year_id,student_id) from student_placement x),
 'guardian',(select jsonb_agg(to_jsonb(x) order by school_id,student_id,subject) from guardian_relationship x),
 'learner',(select jsonb_agg(to_jsonb(x) order by school_id,student_id,subject) from student_account x))
$qa$;
create table public.qa_exam_revision_baseline as select public.qa_exam_revision_protected() snapshot;
revoke all on public.qa_exam_revision_baseline from public,edu_app;
revoke all on function public.qa_exam_revision_protected() from public,edu_app;
create function public.qa_family_exam_revision_audit() returns text language sql stable as $qa$
 with scope as (
   select 'ab100000-0000-4000-8000-000000000001'::uuid school,
   'afa10000-0000-4000-8005-000000000001'::uuid exam,'afa10000-0000-4000-8006-000000000001'::uuid learner
 ), audit_rows as (
   select a.role_name,e.action,e.occurred_at,e.id from public.audit_event e join public.qa_exam_revision_actor a on a.subject=e.actor_subject
   join scope s on (e.school_id,e.resource_id,e.target_resource_id)=(s.school,s.exam,s.learner)
   where e.target_subject is null and e.attendance_session_date is null and e.attendance_status is null and e.attendance_revision is null
 )
 select case when current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
   and (select snapshot from public.qa_exam_revision_baseline) = public.qa_exam_revision_protected()
   and (select count(*) from exam_mark)=1
   and exists(select from exam_mark m join scope s on (m.school_id,m.exam_id,m.student_id)=(s.school,s.exam,s.learner)
              where m.revision=7 and m.current_version=2 and m.approved_version=2 and m.released_version is null)
   and (select count(*) from exam_mark_version)=2 and
   (select array_agg(points order by version) from exam_mark_version v
    join scope s on (v.school_id,v.exam_id,v.student_id)=(s.school,s.exam,s.learner) where v.mark_status='SCORED')
       =array[71.25::numeric,83.50::numeric]
   and (select count(*) from exam_mark_delivery)=2 and
   exists(select from exam_mark_delivery d join scope s on (d.school_id,d.exam_id,d.student_id)=(s.school,s.exam,s.learner)
          where mark_version=1 and withdrawn_at is null) and
   exists(select from exam_mark_delivery d join scope s on (d.school_id,d.exam_id,d.student_id)=(s.school,s.exam,s.learner)
          where mark_version=2 and withdrawn_at is not null)
   and (select count(*) from audit_event)=7
   and (select count(distinct occurred_at) from audit_rows)=7
   and (select array_agg(role_name||':'||action order by occurred_at,id) from audit_rows)
     =array['teacher:exams.marks.recorded','reviewer:exams.marks.approve','publisher:exams.marks.release',
            'teacher:exams.marks.recorded','reviewer:exams.marks.approve','publisher:exams.marks.release',
            'publisher:exams.marks.withdraw']
 then 'verified' else 'unverified' end
$qa$;
revoke all on function public.qa_family_exam_revision_audit() from public,edu_app;
commit;
