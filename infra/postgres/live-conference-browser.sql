-- Fresh, owner-only synthetic conference browser fixture. No demo or production school.
\echo QA_CONFERENCE_FIXTURE_PHASE=fresh
begin;
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from school_conference_slot) or exists(select 1 from school_conference_booking) then
  raise exception 'Expected a fresh disposable conference database';
 end if;
end $qa$;
\echo QA_CONFERENCE_FIXTURE_PHASE=school
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
\echo QA_CONFERENCE_FIXTURE_PHASE=membership
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'conference_author'),('ab100000-0000-4000-8000-000000000001',:'conference_guardian'),
 ('ab100000-0000-4000-8000-000000000001',:'conference_peer'),('ab100000-0000-4000-8000-000000000002',:'conference_foreign');
\echo QA_CONFERENCE_FIXTURE_PHASE=role
insert into school_role(school_id,id,label) values('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001','Synthetic assigned conference educator');
insert into role_permission(school_id,role_id,permission) values('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001','conferences.slots.assigned');
insert into membership_role(school_id,subject,role_id) values('ab100000-0000-4000-8000-000000000001',:'conference_author','ac710000-0000-4000-8000-000000000001');
\echo QA_CONFERENCE_FIXTURE_PHASE=module
insert into school_module_setting(school_id,module_key,enabled,revision) values('ab100000-0000-4000-8000-000000000001','conferences',true,1);
\echo QA_CONFERENCE_FIXTURE_PHASE=academic-year
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'ac710000-0000-4000-8000-000000000002','Synthetic current year',(clock_timestamp() at time zone timezone)::date-7,(clock_timestamp() at time zone timezone)::date+7 from school;
\echo QA_CONFERENCE_FIXTURE_PHASE=class
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000003','Synthetic class one','A'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000004','Synthetic class two','B');
\echo QA_CONFERENCE_FIXTURE_PHASE=assignment
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000003',:'conference_author',false),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000004',:'conference_author',false);
\echo QA_CONFERENCE_FIXTURE_PHASE=student
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000005','SYN-CONF-A','Synthetic first child'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000006','SYN-CONF-B','Synthetic sibling child'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000007','SYN-CONF-C','Synthetic peer child');
\echo QA_CONFERENCE_FIXTURE_PHASE=placement
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000005','ac710000-0000-4000-8000-000000000003'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000006','ac710000-0000-4000-8000-000000000004'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000007','ac710000-0000-4000-8000-000000000004');
\echo QA_CONFERENCE_FIXTURE_PHASE=guardian
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000005',:'conference_guardian'),('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000006',:'conference_guardian'),('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000007',:'conference_peer');
-- Existing sibling history is deliberately seeded and must remain byte-for-byte unchanged.
\echo QA_CONFERENCE_FIXTURE_PHASE=sibling-slot
with d as (select (clock_timestamp() at time zone 'Asia/Kolkata')::date+2 AS service_day)
insert into school_conference_slot(school_id,year_id,class_id,id,facilitator_subject,facilitator_label,label,timezone,service_on,starts_at,ends_at)
 select 'ab100000-0000-4000-8000-000000000001'::uuid,'ac710000-0000-4000-8000-000000000002'::uuid,'ac710000-0000-4000-8000-000000000004'::uuid,'ac710000-0000-4000-8000-000000000008'::uuid,:'conference_author','Synthetic assigned educator','Synthetic sibling conference','Asia/Kolkata',service_day,
 (service_day+time '11:00') at time zone 'Asia/Kolkata',(service_day+time '11:20') at time zone 'Asia/Kolkata' from d;
\echo QA_CONFERENCE_FIXTURE_PHASE=sibling-booking
insert into school_conference_booking(school_id,id,slot_id,student_id,guardian_subject)
 values('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000009','ac710000-0000-4000-8000-000000000008','ac710000-0000-4000-8000-000000000006',:'conference_guardian');
\echo QA_CONFERENCE_FIXTURE_PHASE=baseline
create table public.qa_signed_conference_baseline as select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_slot x) original_slots,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_booking x) original_bookings,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x) audits;
revoke all on table public.qa_signed_conference_baseline from public,edu_app;
\echo QA_CONFERENCE_FIXTURE_PHASE=commit
commit;
