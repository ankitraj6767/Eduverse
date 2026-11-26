insert into permission_catalog(permission,group_name,label,delegable) values
 ('learning.quizzes.manage','Learning','Author and publish quizzes in permitted class courses',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission='learning.quizzes.manage'
    on conflict do nothing;
 end loop;
end $$;
create table learning_quiz (
 school_id uuid not null,
 course_id uuid not null,
 id uuid not null,
 title varchar(140) not null check(length(trim(title))>0),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','ARCHIVED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,course_id,id),
 foreign key(school_id,course_id) references learning_course(school_id,id)
);
create table learning_quiz_question (
 school_id uuid not null,
 course_id uuid not null,
 quiz_id uuid not null,
 id uuid not null,
 position smallint not null check(position between 1 and 50),
 prompt varchar(1000) not null check(length(trim(prompt))>0),
 choices jsonb not null check(jsonb_typeof(choices)='array' and jsonb_array_length(choices) between 2 and 6),
 correct_index integer not null check(correct_index>=0 and correct_index<jsonb_array_length(choices)),
 primary key(school_id,course_id,quiz_id,id),
 unique(school_id,course_id,quiz_id,position),
 foreign key(school_id,course_id,quiz_id) references learning_quiz(school_id,course_id,id)
);
create table learning_quiz_attempt (
 school_id uuid not null,
 course_id uuid not null,
 quiz_id uuid not null,
 student_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 answers jsonb not null check(jsonb_typeof(answers)='object'),
 score smallint not null,
 total smallint not null check(total between 1 and 50),
 submitted_at timestamptz not null default clock_timestamp(),
 primary key(school_id,course_id,quiz_id,student_id),
 unique(school_id,course_id,quiz_id,id),
 foreign key(school_id,course_id,quiz_id) references learning_quiz(school_id,course_id,id),
 foreign key(school_id,student_id) references student(school_id,id),
 check(score between 0 and total)
);
do $$
declare entity text;
begin
 foreach entity in array array['learning_quiz','learning_quiz_question','learning_quiz_attempt'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy quiz_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on learning_quiz,learning_quiz_question,learning_quiz_attempt to edu_app;
grant update(state,revision) on learning_quiz to edu_app;
