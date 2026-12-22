-- Exact one-learner caller confirmation; not independent approval or bulk rollover.
-- No role backfill: existing schools cannot self-escalate a no-holder grant.
-- The existing academic_rollover module remains default-off.
insert into permission_catalog(permission,group_name,label,delegable)
values ('academic_rollover.apply','Academic rollover','Confirm exact reviewed learner rollover',true);
