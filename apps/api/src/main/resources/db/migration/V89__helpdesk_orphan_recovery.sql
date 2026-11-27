-- Independent authorization; no existing role receives this grant automatically.
insert into permission_catalog(permission,group_name,label,delegable)
 values ('helpdesk.queue.recover','Helpdesk','Return an orphaned exact support claim to the open queue',true);
