package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(LearningQuizWriterCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearningQuizWriterCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),SUBJECT=id(3),COURSE=id(4),DRAFT=id(5),FIRST=id(6),PUBLISHED=id(7),PUBLISHED_QUESTION=id(8),LEARNER=id(9),ATTEMPT=id(10),OPERATION=id(11),UNKNOWN=id(12);
    private static final String AUTHOR="synthetic-quiz-writer",PEER="synthetic-quiz-writer-peer",LIMITED="synthetic-quiz-course-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic quiz writer identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/learning-courses/"+COURSE+"/quizzes";}
    }

    @Test void ordinaryDraftAppendAndPublishClosedPrivateReceiptsKeepHistoricalQuizAndPeerUnchanged()throws Exception{
        var f=fixture(AUTHOR,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
        create(f,LIMITED,"Synthetic denied quiz").andExpect(status().isForbidden());
        create(peer,AUTHOR,"Synthetic denied quiz").andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var created=parse(create(f,AUTHOR,"  Synthetic new quiz  ").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().contentTypeCompatibleWith("application/json")));
        keys(created,"id","title","state","revision");
        assertThat(created.get("title").asText()).isEqualTo("Synthetic new quiz");
        assertThat(created.get("state").asText()).isEqualTo("DRAFT");assertThat(created.get("revision").asLong()).isZero();
        UUID quiz=UUID.fromString(created.get("id").asText());assertThat(quiz.version()).isEqualTo(4);assertThat(quiz.toString()).isEqualTo(created.get("id").asText());
        var empty=parse(read(f,AUTHOR,quiz).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        keys(empty,"quiz","questions");assertThat(empty.get("quiz")).isEqualTo(created);assertThat(empty.get("questions").size()).isZero();
        publish(f,AUTHOR,quiz,0).andExpect(status().isConflict());
        var first=parse(append(f,AUTHOR,quiz,0,"  Synthetic first?  ",List.of(" A ","B"),1).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().contentTypeCompatibleWith("application/json")));
        keys(first,"quiz","questions");keys(first.get("quiz"),"id","title","state","revision");
        keys(first.get("questions").get(0),"id","position","prompt","choices","correctIndex");
        assertThat(first.get("quiz").get("revision").asInt()).isEqualTo(1);
        assertThat(first.get("questions").size()).isOne();var question=first.get("questions").get(0);
        assertThat(question.get("position").asInt()).isOne();assertThat(question.get("prompt").asText()).isEqualTo("Synthetic first?");
        assertThat(question.get("choices").get(0).asText()).isEqualTo("A");assertThat(question.get("correctIndex").asInt()).isEqualTo(1);
        append(f,AUTHOR,quiz,0,"Stale",List.of("C","D"),0).andExpect(status().isConflict());
        append(f,AUTHOR,quiz,1,"Duplicate",List.of("A","a"),0).andExpect(status().isBadRequest());
        var second=parse(append(f,AUTHOR,quiz,1,"Synthetic second?",List.of("C","D"),0).andExpect(status().isCreated()));
        assertThat(second.get("quiz").get("revision").asInt()).isEqualTo(2);
        assertThat(second.get("questions").size()).isEqualTo(2);assertThat(second.get("questions").get(0)).isEqualTo(question);
        var secondQuestion=second.get("questions").get(1);keys(secondQuestion,"id","position","prompt","choices","correctIndex");
        assertThat(secondQuestion.get("position").asInt()).isEqualTo(2);
        var publication=parse(publish(f,AUTHOR,quiz,2).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json")));
        keys(publication,"id","title","state","revision");
        assertThat(publication.get("id").asText()).isEqualTo(quiz.toString());assertThat(publication.get("title")).isEqualTo(created.get("title"));
        assertThat(publication.get("state").asText()).isEqualTo("PUBLISHED");assertThat(publication.get("revision").asInt()).isEqualTo(3);
        var closed=parse(read(f,AUTHOR,quiz).andExpect(status().isOk()));assertThat(closed.get("quiz")).isEqualTo(publication);
        assertThat(closed.get("questions")).isEqualTo(second.get("questions"));
        append(f,AUTHOR,quiz,3,"Frozen",List.of("C","D"),0).andExpect(status().isConflict());
        publish(f,AUTHOR,quiz,2).andExpect(status().isConflict());
        read(peer,PEER,quiz).andExpect(status().isNotFound());
        try(var c=db()){
            assertThat(count(c,"select count(*) from learning_quiz where school_id=? and course_id=?",f.school(),COURSE)).isEqualTo(3);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(4);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='learning.quiz.created'",f.school(),AUTHOR,quiz,COURSE)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='learning.quiz.published'",f.school(),AUTHOR,quiz,COURSE)).isOne();
            for(var q:List.of(question,secondQuestion))
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='learning.quiz.question.created'",f.school(),AUTHOR,UUID.fromString(q.get("id").asText()),quiz)).isOne();
        }
        try(var c=db()){
            for(int i=0;i<2;i++){
                String table=i==0?"learning_quiz":"learning_quiz_question";
                String column=i==0?"id":"quiz_id";
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=? and "+column+"<>?")){
                    p.setObject(1,f.school());p.setObject(2,quiz);
                    try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getString(1)).isEqualTo(before.get(i));}
                }
            }
        }
        assertThat(stored(f).get(2)).isEqualTo(before.get(2));assertThat(stored(f).get(4)).isEqualTo(before.get(4));
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realInitialAndDomainWaitsDiscardLateAuthorityIncludingMissingCourseOrQuiz()throws Exception{
        for(String gate:List.of("module","class","course","absentCourse","quiz","absentQuiz","questionCount")){
            var f=fixture(AUTHOR,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");String marker;
                switch(gate){
                    case "module"->{marker="%module_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":learning");}
                    case "class"->{marker="%classroom_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+AUTHOR);}
                    case "course"->{marker="%from learning_course%for share%";exec(blocker,"select id from learning_course where school_id=? and id=? for update",f.school(),COURSE);}
                    case "absentCourse"->{marker="%from learning_course%for share%";exec(blocker,"lock table learning_course in access exclusive mode");}
                    case "quiz"->{marker="%from learning_quiz%for update%";exec(blocker,"select id from learning_quiz where school_id=? and course_id=? and id=? for update",f.school(),COURSE,DRAFT);}
                    case "absentQuiz"->{marker="%from learning_quiz%for update%";exec(blocker,"lock table learning_quiz in access exclusive mode");}
                    default->{marker="%select coalesce(max(position),0)+1%";exec(blocker,"lock table learning_quiz_question in access exclusive mode");}
                }
                var pending=pool.submit(()->(switch(gate){
                    case "absentCourse"->mvc.perform(post(f.path().replace(COURSE.toString(),UNKNOWN.toString())).with(auth(AUTHOR)).contentType("application/json").content("{\"title\":\"Synthetic late quiz\"}"));
                    case "quiz","questionCount"->append(f,AUTHOR,DRAFT,1,"Synthetic late question",List.of("A","B"),0);
                    case "absentQuiz"->publish(f,AUTHOR,UNKNOWN,1);
                    default->create(f,AUTHOR,"Synthetic late quiz");
                }).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        if(gate.equals("class")||gate.equals("quiz"))exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,AUTHOR);
                        else revoke(c,f);
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic late quiz","Synthetic late question","Synthetic retained question");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void realInsertAndAuditWaitsRollBackAllThreeNativeWriterBranches()throws Exception{
        for(String gate:List.of("insert","createAudit","appendAudit","publishAudit")){
            var f=fixture(AUTHOR,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                if(gate.equals("insert"))exec(blocker,"lock table learning_quiz in access exclusive mode");
                else exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->(switch(gate){
                    case "appendAudit"->append(f,AUTHOR,DRAFT,1,"Synthetic late question",List.of("A","B"),0);
                    case "publishAudit"->publish(f,AUTHOR,DRAFT,1);
                    default->create(f,AUTHOR,"Synthetic late quiz");
                }).andReturn().getResponse());
                try{
                    await(observer,pid,gate.equals("insert")?"%insert into learning_quiz%":"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(gate){
                            case "createAudit"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),AUTHOR);
                            case "appendAudit"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='learning'",f.school());
                            case "publishAudit"->exec(c,"update school set active=false where id=?",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic late quiz","Synthetic late question","Synthetic retained question");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void initialDenialDoesNotWaitForNewGrantAndBroadExistingAuthorityRemainsSupported()throws Exception{
        var f=fixture(AUTHOR,false);var before=stored(f);
        try(var c=db()){revoke(c,f);}
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":learning");
            try{
                var pending=pool.submit(()->create(f,AUTHOR,"Synthetic late grant").andReturn().getResponse());
                assertThat(pending.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.quizzes.manage')",f.school(),f.role());}
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        var broad=fixture(AUTHOR,true);
        create(broad,AUTHOR,"Synthetic broad quiz").andExpect(status().isCreated());
    }

    private ResultActions read(Fixture f,String actor,UUID quiz)throws Exception{return mvc.perform(get(f.path()+"/"+quiz).with(auth(actor)));}
    private ResultActions create(Fixture f,String actor,String title)throws Exception{return mvc.perform(post(f.path()).with(auth(actor)).contentType("application/json").content(json.writeValueAsString(Map.of("title",title))));}
    private ResultActions append(Fixture f,String actor,UUID quiz,long revision,String prompt,List<String> choices,int correct)throws Exception{
        return mvc.perform(post(f.path()+"/"+quiz+"/questions").with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("prompt",prompt,"choices",choices,"correctIndex",correct,"expectedRevision",revision))));
    }
    private ResultActions publish(Fixture f,String actor,UUID quiz,long revision)throws Exception{return mvc.perform(put(f.path()+"/"+quiz+"/publication").with(auth(actor)).contentType("application/json").content(json.writeValueAsString(Map.of("expectedRevision",revision))));}
    private com.fasterxml.jackson.databind.JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static void keys(com.fasterxml.jackson.databind.JsonNode value,String...expected){
        var keys=new java.util.HashSet<String>();value.fieldNames().forEachRemaining(keys::add);assertThat(keys).containsExactlyInAnyOrder(expected);
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void revoke(Connection c,Fixture f)throws Exception{exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.quizzes.manage'",f.school(),f.role());}
    private static Fixture fixture(String actor,boolean broad)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),limited=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic quiz writer','#164E63','UTC','en-IN',false)",school,"syn-quiz-write-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,LIMITED);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic quiz author'),(?,?,'Synthetic course only')",school,role,school,limited);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.quizzes.manage'),(?,?,'learning.courses.manage')",school,role,school,limited);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,LIMITED,limited);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',current_date-7,current_date+7)",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'QUIZ','Synthetic subject')",school,YEAR,SUBJECT);
            if(broad)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage')",school,role);
            else exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,LIMITED);
            exec(c,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at) values (?,?,?,?,?,'Synthetic course','Synthetic summary','PUBLISHED',clock_timestamp())",school,YEAR,CLASS,SUBJECT,COURSE);
            exec(c,"insert into learning_quiz(school_id,course_id,id,title,state,revision) values (?,?,?,'Synthetic retained draft','DRAFT',1),(?,?,?,'Synthetic retained published','PUBLISHED',2)",school,COURSE,DRAFT,school,COURSE,PUBLISHED);
            exec(c,"insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values (?,?,?,?,1,'Synthetic retained question',cast(? as jsonb),0),(?,?,?,?,1,'Synthetic retained published question',cast(? as jsonb),1)",school,COURSE,DRAFT,FIRST,"[\"A\",\"B\"]",school,COURSE,PUBLISHED,PUBLISHED_QUESTION,"[\"C\",\"D\"]");
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-QUIZ-WRITE','Synthetic historical learner')",school,LEARNER);
            exec(c,"insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total) values (?,?,?,?,?,?,jsonb_build_object(cast(? as text),1),1,1)",school,COURSE,PUBLISHED,LEARNER,ATTEMPT,OPERATION,PUBLISHED_QUESTION.toString());
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("learning_quiz","learning_quiz_question","learning_quiz_attempt","audit_event","learning_course")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected quiz writer wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}}
    private static long count(Connection c,String sql,Object...args)throws Exception{try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}}
    private static UUID id(int n){return UUID.fromString("a76d0000-0000-4000-8000-%012d".formatted(n));}
}
