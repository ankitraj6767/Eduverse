-- Optional V72+ native signed canteen acceptance, fresh disposable local DB only.
-- Apply after demo-school.sql and bind registrar_subject, reviewer_subject,
-- publisher_subject, guardian_subject, student_subject (fixture helper output order).
--   EDUVERSE_SMOKE_CANTEEN_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-canteen-live/menu-publication.test.mjs
-- Afterward, select public.qa_v72_canteen_audit() as disposable migration owner;
-- expect 'unchanged'. No canteen setting, category or menu is seeded.
begin;
insert into school_membership(school_id,subject,active) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject',true),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject',true),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject',true),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject',false),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject',true),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject',true),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject',true),
 ('ab100000-0000-4000-8000-000000000002', :'guardian_subject',true);
create temporary table qa_canteen_roles(role_id uuid,label varchar(100),subject varchar(255),grants text[]) on commit drop;
insert into qa_canteen_roles values
 ('ac720000-0000-4000-8000-000000000001','Synthetic category and module manager', :'registrar_subject',
   array['schools.modules.manage','canteen.categories.manage']),
 ('ac720000-0000-4000-8000-000000000002','Synthetic menu author and overlapping approval grant', :'reviewer_subject',
   array['canteen.read','canteen.menus.manage','canteen.menus.publish']),
 ('ac720000-0000-4000-8000-000000000003','Synthetic independent canteen publisher', :'publisher_subject',
   array['canteen.read','canteen.menus.publish']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_canteen_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,x.permission from qa_canteen_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.grants) as x(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_canteen_roles f join school_role r on r.id=f.role_id;

-- This owner-only synthetic verifier emits no identity, schedule, or audit row.
create function public.qa_v72_canteen_audit() returns text language sql stable as $qa$
 with category as (
  select school_id,id from school_canteen_category
  where school_id='ab100000-0000-4000-8000-000000000001'
    and code='QA-LUNCH' and label='Synthetic Renamed Category' and not enabled and revision=1
 ), menu as (
  select m.* from school_canteen_menu m join category c on (m.school_id,m.category_id)=(c.school_id,c.id)
  where m.state='WITHDRAWN' and m.revision=3 and m.category_label='Synthetic Original Lunch'
    and m.starts_at='12:20'::time and m.ends_at='13:25'::time and m.timezone='Asia/Kolkata'
    and m.foods='["Rice","Lentils","Carrots"]'::jsonb
    and m.starts_instant=((m.serving_on+m.starts_at) at time zone 'Asia/Kolkata')
    and m.ends_instant=((m.serving_on+m.ends_at) at time zone 'Asia/Kolkata')
    and m.author_subject=m.editor_subject and m.author_subject<>m.publisher_subject
 ), events as (
  select school_id,id,author_subject actor,'canteen.menu.drafted' as action from menu
  union all select school_id,id,editor_subject,'canteen.menu.edited' from menu
  union all select school_id,id,publisher_subject,'canteen.menu.published' from menu
  union all select school_id,id,publisher_subject,'canteen.menu.withdrawn' from menu
 )
 select case when (select count(*) from menu)=1 and (select count(*) from school_canteen_menu)=1
   and (select count(*) from audit_event where action like 'canteen.menu.%')=4
   and not exists(select 1 from events e where (select count(*) from audit_event a
     where (a.school_id,a.resource_id,a.actor_subject,a.action)=(e.school_id,e.id,e.actor,e.action)
       and a.target_resource_id is null)<>1)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v72_canteen_audit() from public, edu_app;
commit;
