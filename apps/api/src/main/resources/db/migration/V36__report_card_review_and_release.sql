create table school_report_card_review (
 school_id uuid not null,
 card_id uuid not null,
 review_revision bigint not null default 0 check(review_revision between 0 and 9007199254740991),
 approved_version bigint,
 released_version bigint,
 primary key(school_id,card_id),
 foreign key(school_id,card_id) references school_report_card(school_id,id),
 foreign key(school_id,card_id,approved_version) references school_report_card_revision(school_id,card_id,version),
 foreign key(school_id,card_id,released_version) references school_report_card_revision(school_id,card_id,version)
);
alter table school_report_card_review enable row level security;
alter table school_report_card_review force row level security;
create policy review_tenant on school_report_card_review
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_report_card_review to edu_app;
grant update(review_revision,approved_version,released_version) on school_report_card_review to edu_app;

-- A newer released mark does not implicitly revoke historical delivery.
-- An explicit withdrawal is irreversible for that exact mark version.
create table exam_mark_delivery (
 school_id uuid not null,
 exam_id uuid not null,
 student_id uuid not null,
 mark_version bigint not null,
 withdrawn_at timestamptz,
 primary key(school_id,exam_id,student_id,mark_version),
 foreign key(school_id,exam_id,student_id,mark_version) references exam_mark_version(school_id,exam_id,student_id,version)
);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into exam_mark_delivery(school_id,exam_id,student_id,mark_version)
      select school_id,exam_id,student_id,released_version from exam_mark
      where school_id=tenant and released_version is not null;
 end loop;
end $$;
alter table exam_mark_delivery enable row level security;
alter table exam_mark_delivery force row level security;
create policy mark_delivery_tenant on exam_mark_delivery
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on exam_mark_delivery to edu_app;
grant update(withdrawn_at) on exam_mark_delivery to edu_app;
