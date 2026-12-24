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
@Import(LearningQuizStaffReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearningQuizStaffReadCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),SUBJECT=id(3),COURSE=id(4),DRAFT=id(5),FIRST=id(6),PUBLISHED=id(7),PUBLISHED_QUESTION=id(8),LEARNER=id(9),ATTEMPT=id(10),OPERATION=id(11),UNKNOWN=id(12);
    private static final String AUTHOR="synthetic-quiz-staff-read",PEER="synthetic-quiz-staff-read-peer",LIMITED="synthetic-quiz-staff-read-course-only",LEARNER_ACTOR="synthetic-quiz-staff-read-learner";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic quiz writer identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/learning-courses/"+COURSE+"/quizzes";}
    }

    @Test void currentExactStaffReadsKeepPrivateAnswerKeyAndLearnerProjectionSeparate()throws Exception{
        var f=fixture(AUTHOR,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
        var capability=parse(capability(f,AUTHOR).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json")));
        keys(capability,"courseTitle","courseState","classLabel","section","yearLabel");
        assertThat(capability.get("courseTitle").asText()).isEqualTo("Synthetic course");
        var first=parse(list(f,AUTHOR,1,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(first.size()).isOne();keys(first.get(0),"id","title","state","revision");
        assertThat(first.get(0).get("id").asText()).isEqualTo(DRAFT.toString());assertThat(first.get(0).get("state").asText()).isEqualTo("DRAFT");
        var second=parse(list(f,AUTHOR,1,DRAFT).andExpect(status().isOk()));
        assertThat(second.size()).isOne();assertThat(second.get(0).get("id").asText()).isEqualTo(PUBLISHED.toString());
        assertThat(parse(list(f,AUTHOR,1,PUBLISHED).andExpect(status().isOk())).isEmpty()).isTrue();
        var paper=parse(read(f,AUTHOR,DRAFT).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json")));
        keys(paper,"quiz","questions");keys(paper.get("quiz"),"id","title","state","revision");
        assertThat(paper.get("quiz")).isEqualTo(first.get(0));assertThat(paper.get("questions").size()).isOne();
        var question=paper.get("questions").get(0);keys(question,"id","position","prompt","choices","correctIndex");
        assertThat(question.get("id").asText()).isEqualTo(FIRST.toString());assertThat(question.get("position").asInt()).isOne();
        assertThat(question.get("prompt").asText()).isEqualTo("Synthetic retained question");assertThat(question.get("correctIndex").asInt()).isZero();
        for(String actor:List.of(LIMITED,LEARNER_ACTOR)){
            denied(capability(f,actor));denied(list(f,actor,1,null));denied(read(f,actor,DRAFT));
        }
        denied(read(peer,AUTHOR,DRAFT));read(f,AUTHOR,UNKNOWN).andExpect(status().isNotFound());
        var learnerPath="/api/v1/schools/"+f.school()+"/my-learning/courses/"+COURSE+"/quizzes";
        mvc.perform(get(learnerPath+"/"+DRAFT).with(auth(LEARNER_ACTOR))).andExpect(status().isNotFound());
        var member=parse(mvc.perform(get(learnerPath+"/"+PUBLISHED).with(auth(LEARNER_ACTOR))).andExpect(status().isOk()));
        keys(member,"quiz","questions");keys(member.get("questions").get(0),"id","position","prompt","choices");
        assertThat(member.get("questions").get(0).has("correctIndex")).isFalse();
        var score=parse(mvc.perform(get(learnerPath+"/"+PUBLISHED+"/attempt").with(auth(LEARNER_ACTOR))).andExpect(status().isOk()));
        keys(score,"score","total");assertThat(score.get("score").asInt()).isOne();assertThat(score.get("total").asInt()).isOne();
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var broad=fixture(AUTHOR,true);list(broad,AUTHOR,2,null).andExpect(status().isOk());read(broad,AUTHOR,DRAFT).andExpect(status().isOk());
    }

    @Test void realModuleListEmptyPointAbsentAndQuestionWaitsReproveCurrentPrivateAuthority()throws Exception{
        for(String gate:List.of("module","list","empty","point","absent","questions","capability")){
            var f=fixture(AUTHOR,false);var peer=fixture(PEER,false);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");String marker;
                switch(gate){
                    case "module"->{marker="%module_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":learning");}
                    case "list","empty"->{marker="%from learning_quiz%order by id limit%";exec(blocker,"lock table learning_quiz in access exclusive mode");}
                    case "point"->{marker="%from learning_quiz%for share%";exec(blocker,"select id from learning_quiz where school_id=? and course_id=? and id=? for update",f.school(),COURSE,DRAFT);}
                    case "absent"->{marker="%from learning_quiz%for share%";exec(blocker,"lock table learning_quiz in access exclusive mode");}
                    case "questions"->{marker="%correct_index%from learning_quiz_question%";exec(blocker,"lock table learning_quiz_question in access exclusive mode");}
                    default->{marker="%course_title%join academic_class%";exec(blocker,"lock table academic_class in access exclusive mode");}
                }
                var pending=pool.submit(()->(switch(gate){
                    case "list","module"->list(f,AUTHOR,2,null);
                    case "empty"->list(f,AUTHOR,2,PUBLISHED);
                    case "point","questions"->read(f,AUTHOR,DRAFT);
                    case "absent"->read(f,AUTHOR,UNKNOWN);
                    default->capability(f,AUTHOR);
                }).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "questions"->exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,AUTHOR);
                            case "empty"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='learning'",f.school());
                            case "point"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),AUTHOR);
                            case "capability"->exec(c,"update school set active=false where id=?",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic retained draft","Synthetic retained question","Synthetic course","correctIndex","choices");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void initiallyUnauthorizedRoleNeverWaitsForNewQuizGrantAcrossHeldModuleKey()throws Exception{
        var f=fixture(AUTHOR,false);var before=stored(f);
        try(var c=db()){revoke(c,f);}
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":learning");
            try{
                var pending=pool.submit(()->read(f,AUTHOR,DRAFT).andReturn().getResponse());
                assertThat(pending.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.quizzes.manage')",f.school(),f.role());}
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        read(f,AUTHOR,DRAFT).andExpect(status().isOk());
    }

    private ResultActions capability(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()+"/capabilities").with(auth(actor)));}
    private ResultActions list(Fixture f,String actor,int limit,UUID after)throws Exception{
        var req=get(f.path()).queryParam("limit",Integer.toString(limit)).with(auth(actor));
        if(after!=null)req.queryParam("after",after.toString());return mvc.perform(req);
    }
    private ResultActions read(Fixture f,String actor,UUID quiz)throws Exception{return mvc.perform(get(f.path()+"/"+quiz).with(auth(actor)));}
    private void denied(ResultActions result)throws Exception{
        var denied=result.andExpect(status().isForbidden()).andReturn().getResponse();
        assertThat(denied.getContentAsString()).doesNotContain("Synthetic retained draft","Synthetic retained question","Synthetic course","correctIndex","choices");
    }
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
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic quiz writer','#164E63','UTC','en-IN',false)",school,"syn-quiz-staff-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,actor,school,LIMITED,school,LEARNER_ACTOR);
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
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,LEARNER,CLASS);
            exec(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,LEARNER,LEARNER_ACTOR);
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
    private static UUID id(int n){return UUID.fromString("a76e0000-0000-4000-8000-%012d".formatted(n));}
}
