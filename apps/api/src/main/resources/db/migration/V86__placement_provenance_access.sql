-- Read-only opt-in capability. No enrollment lifecycle state is created or inferred.
insert into school_module_catalog values ('placement_provenance',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('placement_provenance.read','Placement provenance','Review exact dated staff placement and recorded promotion provenance',true);
