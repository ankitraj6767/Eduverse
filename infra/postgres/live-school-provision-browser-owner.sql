-- Closed migration-owner verdict only. No codes, hashes, IDs, subjects or rows emitted.
with baseline as(select * from public.qa_provision_before), expected as(
 select 'qa-private-kolkata'::text slug,'Synthetic Kolkata Academy'::text name,'#0A224F'::text color,
 'Asia/Kolkata'::text zone,'en-IN'::text locale,'new-member@example.test'::text email,owner_a as owner,operator_actor from baseline
 union all
 select 'qa-private-london','Synthetic London Academy','#5B217A','Europe/London','en-GB','school-owner@example.test',owner_b,operator_actor from baseline
), matched as(
 select s.id school_id,r.id role_id,i.id invite_id,e.owner,e.operator_actor
 from expected e
 join school s on s.slug=e.slug and s.display_name=e.name and s.brand_color=e.color and s.timezone=e.zone and s.locale=e.locale
  and s.public_enabled=false and s.active=true
 join school_role r on r.school_id=s.id and r.label='School owner'
 join school_member_invite i on i.school_id=s.id and i.bootstrap_owner_role_id=r.id and i.email=e.email
  and i.redeemed_subject=e.owner and i.redeemed_at is not null and i.revoked_at is null and i.expires_at>i.redeemed_at
  and i.guardian_student_id is null and i.student_account_student_id is null
 join school_membership m on m.school_id=s.id and m.subject=e.owner and m.active
 join membership_role mr on mr.school_id=s.id and mr.subject=e.owner and mr.role_id=r.id
 where not exists(select permission from permission_catalog except select permission from role_permission where school_id=s.id and role_id=r.id)
   and not exists(select permission from role_permission where school_id=s.id and role_id=r.id except select permission from permission_catalog)
), audit_expected as(
 select school_id,operator_actor actor,'platform.school.provisioned'::text action,school_id resource,role_id target_resource,null::text target from matched
 union all select school_id,operator_actor,'platform.owner-invite.issued',invite_id,null,null from matched
 union all select school_id,owner,'platform.owner.bootstrap-redeemed',role_id,null,owner from matched
 union all select school_id,owner,'school.invite.redeemed',invite_id,null,owner from matched
)
select case when
 current_user='edu_migrate' and current_database()='eduverse'
 and inet_server_addr() in ('127.0.0.1'::inet,'::1'::inet) and current_setting('server_version_num')::int=170012
 and (select count(*) from baseline)=1 and (select contents from baseline)=public.qa_provision_controls()
 and (select count(*) from school)=3 and (select count(*) from school where public_enabled=false)=2
 and (select count(*) from matched)=2
 and (select count(distinct school_id) from matched)=2 and (select count(distinct role_id) from matched)=2
 and (select count(distinct invite_id) from matched)=2 and (select count(distinct owner) from matched)=2
 and (select count(*) from school_role)=3 and (select count(*) from school_membership)=3
 and (select count(*) from membership_role)=3 and (select count(*) from school_member_invite)=2
 and (select count(*) from role_permission)=1+2*(select count(*) from permission_catalog)
 and not exists(select 1 from school_membership m cross join baseline b where m.subject=b.operator_actor)
 and (select count(*) from audit_event)=8
 and not exists(select 1 from audit_expected e where (select count(*) from audit_event a
  where a.school_id=e.school_id and a.actor_subject=e.actor and a.action=e.action and a.resource_id=e.resource
    and a.target_resource_id is not distinct from e.target_resource and a.target_subject is not distinct from e.target)<>1)
 then 'unchanged' else 'unexpected change' end;
