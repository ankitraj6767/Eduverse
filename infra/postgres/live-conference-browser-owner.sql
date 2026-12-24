-- Private owner comparison; no account IDs, appointment data or audit payload printed.
with source as (
 select * from school_conference_slot where school_id='ab100000-0000-4000-8000-000000000001' and year_id='ac710000-0000-4000-8000-000000000002' and class_id='ac710000-0000-4000-8000-000000000003'
 and facilitator_subject=:'conference_author' and facilitator_label='Synthetic assigned educator' and label='Synthetic original conference'
 and timezone='Asia/Kolkata' and state='OPEN' and revision=2
 and starts_at at time zone timezone=service_on+time '09:00' and ends_at at time zone timezone=service_on+time '09:20'
), destination as (
 select * from school_conference_slot where school_id='ab100000-0000-4000-8000-000000000001' and year_id='ac710000-0000-4000-8000-000000000002' and class_id='ac710000-0000-4000-8000-000000000003'
 and facilitator_subject=:'conference_author' and facilitator_label='Synthetic assigned educator' and label='Synthetic replacement conference'
 and timezone='Asia/Kolkata' and state='OPEN' and revision=2
 and starts_at at time zone timezone=service_on+time '10:00' and ends_at at time zone timezone=service_on+time '10:20'
), old_booking as (
 select b.* from school_conference_booking b join source s on (b.school_id,b.slot_id)=(s.school_id,s.id)
 where b.student_id='ac710000-0000-4000-8000-000000000005' and b.guardian_subject=:'conference_guardian' and b.cancelled_by=:'conference_guardian' and b.cancelled_at is not null
), new_booking as (
 select b.* from school_conference_booking b join destination d on (b.school_id,b.slot_id)=(d.school_id,d.id)
 where b.student_id='ac710000-0000-4000-8000-000000000005' and b.guardian_subject=:'conference_guardian' and b.cancelled_by=:'conference_guardian' and b.cancelled_at is not null
), correct_audits as (
 select a.id,a.action,a.resource_id from audit_event a join old_booking o on a.school_id=o.school_id join new_booking n on a.school_id=n.school_id
 where (a.actor_subject=:'conference_author' and a.action='conferences.slot.created' and a.target_resource_id='ac710000-0000-4000-8000-000000000003' and a.resource_id in(o.slot_id,n.slot_id))
 or (a.actor_subject=:'conference_guardian' and a.action in('conferences.reservation.created','conferences.reservation.cancelled') and
 ((a.resource_id=o.id and a.target_resource_id=o.slot_id) or (a.resource_id=n.id and a.target_resource_id=n.slot_id)))
 or (a.actor_subject=:'conference_guardian' and a.action='conferences.reservation.rescheduled' and a.resource_id=n.id and a.target_resource_id=o.id)
), current_setup as (select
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
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_slot x where x.id='ac710000-0000-4000-8000-000000000008') original_slots,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_conference_booking x where x.id='ac710000-0000-4000-8000-000000000009') original_bookings,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x where not exists(select 1 from correct_audits a where a.id=x.id)) audits
)
select case when
 (select count(*) from school_conference_slot)=3 and (select count(*) from source)=1 and (select count(*) from destination)=1
 and (select service_on from source)=(select service_on from destination)
 and (select count(*) from school_conference_booking)=3 and (select count(*) from old_booking)=1 and (select count(*) from new_booking)=1
 and (select booked_at from old_booking)<=(select booked_at from new_booking)
 and (select cancelled_at from old_booking)<=(select cancelled_at from new_booking)
 and (select booked_at from new_booking)<=(select cancelled_at from new_booking)
 and (select count(*) from correct_audits)=7
 and (select count(*) from correct_audits where action='conferences.slot.created')=2
 and (select count(*) from correct_audits where action='conferences.reservation.created')=2
 and (select count(*) from correct_audits where action='conferences.reservation.cancelled')=2
 and (select count(distinct resource_id) from correct_audits where action='conferences.slot.created')=2
 and (select count(distinct resource_id) from correct_audits where action='conferences.reservation.created')=2
 and (select count(distinct resource_id) from correct_audits where action='conferences.reservation.cancelled')=2
 and (select count(*) from correct_audits where action='conferences.reservation.rescheduled')=1
 and (select count(*) from audit_event where action like 'conferences.%')=7
 and (select count(*) from public.qa_signed_conference_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_conference_baseline b)
 then 'unchanged' else 'unexpected change' end;
