-- Run as the synthetic migration owner only; never grant the app audit read access.
select case when (select count(*) from student where revision=0 and
   ((school_id,id,display_name) = ('ab100000-0000-4000-8000-000000000001','ab410000-0000-4000-8000-000000000001','Synthetic JWT Cedar')
    or (school_id,id,display_name) = ('ab100000-0000-4000-8000-000000000002','ab410000-0000-4000-8000-000000000002','Synthetic JWT Willow'))) = 2
  and not exists(select 1 from audit_event where resource_id in
    ('ab410000-0000-4000-8000-000000000001','ab410000-0000-4000-8000-000000000002'))
  then 'unchanged' else 'unexpected change' end;
