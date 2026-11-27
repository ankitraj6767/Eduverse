-- Applicant ownership is verified against an existing public submission, not a staff permission.
insert into school_module_catalog(module_key,default_enabled) values ('applicant_cancellation',false);
