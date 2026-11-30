insert into school(id,slug,display_name,brand_color,timezone,locale) values
('31000000-0000-4000-8000-000000000001','restore-fixture-one','Synthetic only one','#000000','UTC','en'),
('31000000-0000-4000-8000-000000000002','restore-fixture-two','Synthetic only two','#000000','UTC','en');
insert into admission_pipeline(school_id,id,label) values
('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000003','Synthetic only pipeline');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values
('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000003','intake','Synthetic intake',true,'OPEN',0);
insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values
('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000004',
 '31000000-0000-4000-8000-000000000003','SYNTHETIC-ONLY','Synthetic applicant','intake');
