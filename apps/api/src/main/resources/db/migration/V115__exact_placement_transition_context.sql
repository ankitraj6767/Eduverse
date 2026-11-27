-- Exact school-local observation of configured academic year facts only.
-- No roles receive it automatically; no transition, enrollment state or row change.
insert into school_module_catalog(module_key,default_enabled) values ('placement_lifecycle',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('placement_lifecycle.preview','Placement transition context','Review configured dates for one exact known placement',true);
