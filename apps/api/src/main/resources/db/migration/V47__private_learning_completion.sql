create table learning_completion (
 school_id uuid not null,
 course_id uuid not null,
 lesson_id uuid not null,
 student_id uuid not null,
 completed_on date not null,
 created_at timestamptz not null default now(),
 primary key(school_id,course_id,student_id,lesson_id),
 foreign key(school_id,course_id,lesson_id) references learning_lesson(school_id,course_id,id),
 foreign key(school_id,student_id) references student(school_id,id)
);
alter table learning_completion enable row level security;
alter table learning_completion force row level security;
create policy learning_completion_tenant on learning_completion
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on learning_completion to edu_app;
