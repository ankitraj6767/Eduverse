package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(LearningQuizMemberReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LearningQuizMemberReadAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),SUBJECT=id(3),COURSE=id(4),LEARNER=id(5),
        SIBLING=id(6),QUIZ=id(7),UNATTEMPTED=id(8),QUESTION=id(9),QUESTION2=id(10),
        ATTEMPT=id(11),PEER_ATTEMPT=id(12),OP=id(13),PEER_OP=id(14);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture claims only");};}
    }
    record Fixture(UUID school,String learner,String guardian,String peer){}
    record Wait(String route,String table,String marker,String loss,boolean guardian){}

    @Test void exactLearnerPaperAndScoreOnlyGuardianProjectionsPreserveEveryStoredRow()throws Exception{
        var f=seed("primary");var foreign=seed("foreign");
        String before=snapshot(f),foreignBefore=snapshot(foreign);
        var list=wire(read(f,own(f),f.learner()));
        assertThat(list.size()).isEqualTo(2);
        fields(list.get(0),"id","title","state","revision");
        assertThat(list.get(0).get("id").asText()).isEqualTo(QUIZ.toString());
        assertThat(wire(read(f,own(f)+"?after="+UNATTEMPTED,f.learner())).isEmpty()).isTrue();
        var paper=wire(read(f,own(f)+"/"+QUIZ,f.learner()));
        fields(paper,"quiz","questions");fields(paper.get("quiz"),"id","title","state","revision");
        assertThat(paper.get("questions").size()).isEqualTo(2);
        for(var question:paper.get("questions"))fields(question,"id","position","prompt","choices");
        var score=wire(read(f,own(f)+"/"+QUIZ+"/attempt",f.learner()));
        fields(score,"score","total");assertThat(score.get("score").asInt()).isOne();
        assertThat(score.get("total").asInt()).isEqualTo(2);
        var family=wire(read(f,familyList(f,LEARNER),f.guardian()));
        assertThat(family.size()).isOne();fields(family.get(0),"id","title","score","total");
        assertThat(family.get(0).get("id").asText()).isEqualTo(QUIZ.toString());
        assertThat(family.get(0).get("score").asInt()).isOne();
        assertThat(wire(read(f,familyScore(f,LEARNER,QUIZ),f.guardian()))).isEqualTo(score);
        var sibling=wire(read(f,familyScore(f,SIBLING,QUIZ),f.guardian()));
        fields(sibling,"score","total");assertThat(sibling.get("score").asInt()).isZero();
        assertThat(wire(read(f,familyScore(f,SIBLING,QUIZ),f.peer()))).isEqualTo(sibling);
        assertThat(wire(read(f,familyList(f,LEARNER)+"?after="+QUIZ,f.guardian())).isEmpty()).isTrue();
        denied(read(f,own(f)+"/"+UNATTEMPTED+"/attempt",f.learner()));
        denied(read(f,familyScore(f,LEARNER,UNATTEMPTED),f.guardian()));
        denied(read(f,familyScore(f,LEARNER,QUIZ),f.peer()));
        denied(read(f,own(f)+"/"+QUIZ,f.guardian()));
        denied(read(foreign,familyScore(foreign,LEARNER,QUIZ),f.guardian()));
        assertThat(snapshot(f)).isEqualTo(before);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
    }

    @Test void lateCurrentAuthorityLossAfterFinalActualReadWaitNeverReturnsQuizOrScore()throws Exception{
        var foreign=seed("peer-control");String foreignBefore=snapshot(foreign);
        for(var wait:List.of(
            new Wait("list","learning_quiz","from learning_quiz where","member",false),
            new Wait("empty-list","learning_quiz","from learning_quiz where","school",false),
            new Wait("paper","learning_quiz_question","select id,position,prompt,choices","member",false),
            new Wait("own-score","learning_quiz_attempt","select score,total","year",false),
            new Wait("missing-score","learning_quiz_attempt","select score,total","member",false),
            new Wait("family-score","learning_quiz_attempt","select score,total","school",true),
            new Wait("family-list","learning_quiz_attempt","select q.id,q.title,a.score,a.total","member",true),
            new Wait("empty-family","learning_quiz_attempt","select q.id,q.title,a.score,a.total","year",true))){
            var f=seed("wait-"+wait.route());String before=snapshot(f);
            String actor=wait.guardian()?f.guardian():f.learner();
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                execute(blocker,"lock table "+wait.table()+" in access exclusive mode");
                long pid=count(blocker,"select pg_backend_pid()");
                var pending=pool.submit(()->read(f,route(f,wait.route()),actor));
                try{
                    await(pid,wait.marker());
                    try(var independent=db()){
                        scope(independent,f.school());
                        switch(wait.loss()){
                            case "member" -> update(independent,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                            case "school" -> update(independent,"update school set active=false where id=?",f.school());
                            case "year" -> update(independent,"update academic_year set ends_on=(clock_timestamp() at time zone 'UTC')::date-1 where school_id=? and id=?",f.school(),YEAR);
                            default -> throw new AssertionError();
                        }
                        independent.commit();
                    }
                }finally{blocker.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS));
            }
            assertThat(snapshot(f)).as(wait.route()).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        }
    }

    @Test void existingExactLinkRowWaitCannotReturnAfterCommittedRevocation()throws Exception{
        var foreign=seed("link-peer");String foreignBefore=snapshot(foreign);
        for(boolean guardian:List.of(false,true)){
            var f=seed(guardian?"guardian-revoke":"learner-revoke");String before=snapshot(f);
            String relation=guardian?"guardian_relationship":"student_account";
            String actor=guardian?f.guardian():f.learner();
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                scope(blocker,f.school());
                execute(blocker,"select student_id from "+relation+" where school_id=? and student_id=? and subject=? for update",
                    f.school(),LEARNER,actor);
                long pid=count(blocker,"select pg_backend_pid()");
                var pending=pool.submit(()->read(f,guardian?familyScore(f,LEARNER,QUIZ):own(f)+"/"+QUIZ+"/attempt",actor));
                try{
                    await(pid,"l join school_membership");
                    update(blocker,"update "+relation+" set revoked_at=clock_timestamp() where school_id=? and student_id=? and subject=? and revoked_at is null",
                        f.school(),LEARNER,actor);
                    blocker.commit();
                }finally{blocker.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS));
            }
            var sibling=wire(read(f,familyScore(f,SIBLING,QUIZ),f.peer()));
            assertThat(sibling.get("score").asInt()).isZero();
            assertThat(snapshot(f)).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        }
    }

    private String route(Fixture f,String kind){
        return switch(kind){
            case "list" -> own(f);
            case "empty-list" -> own(f)+"?after="+UNATTEMPTED;
            case "paper" -> own(f)+"/"+QUIZ;
            case "own-score" -> own(f)+"/"+QUIZ+"/attempt";
            case "missing-score" -> own(f)+"/"+UNATTEMPTED+"/attempt";
            case "family-score" -> familyScore(f,LEARNER,QUIZ);
            case "family-list" -> familyList(f,LEARNER);
            case "empty-family" -> familyList(f,LEARNER)+"?after="+QUIZ;
            default -> throw new AssertionError();
        };
    }
    private static String base(Fixture f){return "/api/v1/schools/"+f.school()+"/my-learning";}
    private static String own(Fixture f){return base(f)+"/courses/"+COURSE+"/quizzes";}
    private static String familyList(Fixture f,UUID child){return base(f)+"/children/"+child+"/courses/"+COURSE+"/quiz-scores";}
    private static String familyScore(Fixture f,UUID child,UUID quiz){return base(f)+"/children/"+child+"/courses/"+COURSE+"/quizzes/"+quiz+"/score";}
    private ResultActions read(Fixture f,String path,String actor)throws Exception{
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode wire(ResultActions result)throws Exception{
        var raw=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getHeader("Content-Range")).isNull();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,65536);
        return json.readTree(raw.getContentAsByteArray());
    }
    private void denied(ResultActions result)throws Exception{
        var denied=result.andExpect(status().isNotFound())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON)).andReturn();
        var problem=json.readTree(denied.getResponse().getContentAsByteArray());
        // ApiErrors emits only a generic RFC ProblemDetail. Its title is the
        // HTTP reason phrase, not the private quiz title; the instance is
        // limited to the caller's already supplied request path.
        fields(problem,"type","title","status","instance");
        assertThat(problem.get("type").isTextual()&&problem.get("type").asText().equals("about:blank")).isTrue();
        assertThat(problem.get("title").isTextual()&&problem.get("title").asText().equals("Not Found")).isTrue();
        assertThat(problem.get("status").isIntegralNumber()&&problem.get("status").asInt()==404).isTrue();
        assertThat(problem.get("instance").isTextual()&&problem.get("instance").asText().equals(denied.getRequest().getRequestURI())).isTrue();
        // Exact allowed fields and values prohibit private quiz metadata,
        // prompt/choice content, attempt data, and unrequested identifiers.
    }
    private static void fields(JsonNode node,String...expected){
        var actual=new HashSet<String>();node.fieldNames().forEachRemaining(actual::add);
        assertThat(actual).isEqualTo(Set.of(expected));
    }

    private static Fixture seed(String suffix)throws Exception{
        UUID school=UUID.randomUUID();
        String learner="synthetic-quiz-current-learner-"+suffix,guardian="synthetic-quiz-current-guardian-"+suffix,
            peer="synthetic-quiz-current-peer-"+suffix;
        try(var c=db()){
            scope(c,school);
            update(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values(?,?,'Synthetic quiz school','#164E63','UTC','en-IN')",school,"quiz-current-"+school);
            update(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values(?,'learning',true,1)",school);
            for(String actor:List.of(learner,guardian,peer))update(c,"insert into school_membership(school_id,subject) values(?,?)",school,actor);
            update(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values(?,?,'Synthetic year',(clock_timestamp() at time zone 'UTC')::date-7,(clock_timestamp() at time zone 'UTC')::date+7)",school,YEAR);
            update(c,"insert into academic_class(school_id,year_id,id,label,section) values(?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            update(c,"insert into academic_subject(school_id,year_id,id,code,label) values(?,?,?,'SYN','Synthetic subject')",school,YEAR,SUBJECT);
            update(c,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,published_at) values(?,?,?,?,?,'Synthetic course','Summary','PUBLISHED',clock_timestamp())",school,YEAR,CLASS,SUBJECT,COURSE);
            update(c,"insert into student(school_id,id,student_number,display_name) values(?,?,'SYN-1','Synthetic learner')",school,LEARNER);
            update(c,"insert into student(school_id,id,student_number,display_name) values(?,?,'SYN-2','Synthetic sibling')",school,SIBLING);
            for(UUID student:List.of(LEARNER,SIBLING))update(c,"insert into student_placement(school_id,year_id,student_id,class_id) values(?,?,?,?)",school,YEAR,student,CLASS);
            update(c,"insert into student_account(school_id,student_id,subject) values(?,?,?)",school,LEARNER,learner);
            update(c,"insert into guardian_relationship(school_id,student_id,subject) values(?,?,?)",school,LEARNER,guardian);
            update(c,"insert into guardian_relationship(school_id,student_id,subject) values(?,?,?)",school,SIBLING,guardian);
            update(c,"insert into guardian_relationship(school_id,student_id,subject) values(?,?,?)",school,SIBLING,peer);
            update(c,"insert into learning_quiz(school_id,course_id,id,title,state,revision) values(?,?,?,'Synthetic quiz','PUBLISHED',3)",school,COURSE,QUIZ);
            update(c,"insert into learning_quiz(school_id,course_id,id,title,state,revision) values(?,?,?,'Synthetic unattempted quiz','PUBLISHED',2)",school,COURSE,UNATTEMPTED);
            update(c,"insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values(?,?,?,?,1,'First?', '[\"A\",\"B\"]'::jsonb,1)",school,COURSE,QUIZ,QUESTION);
            update(c,"insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values(?,?,?,?,2,'Second?', '[\"C\",\"D\"]'::jsonb,0)",school,COURSE,QUIZ,QUESTION2);
            update(c,"insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values(?,?,?,?,1,'Unattempted?', '[\"A\",\"B\"]'::jsonb,0)",school,COURSE,UNATTEMPTED,QUESTION);
            update(c,"insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total) values(?,?,?,?,?,?,cast(? as jsonb),1,2)",school,COURSE,QUIZ,LEARNER,ATTEMPT,OP,
                "{\""+QUESTION+"\":1,\""+QUESTION2+"\":1}");
            update(c,"insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total) values(?,?,?,?,?,?,cast(? as jsonb),0,2)",school,COURSE,QUIZ,SIBLING,PEER_ATTEMPT,PEER_OP,
                "{\""+QUESTION+"\":0,\""+QUESTION2+"\":1}");
            c.commit();
        }
        return new Fixture(school,learner,guardian,peer);
    }

    private static String snapshot(Fixture f)throws Exception{
        try(var c=db()){
            scope(c,f.school());
            try(var p=c.prepareStatement("""
                select md5(
                  coalesce((select string_agg(row_to_json(q)::text,'|' order by q.course_id,q.id) from learning_quiz q where q.school_id=?),'')||'/'||
                  coalesce((select string_agg(row_to_json(q)::text,'|' order by q.course_id,q.quiz_id,q.id) from learning_quiz_question q where q.school_id=?),'')||'/'||
                  coalesce((select string_agg(row_to_json(a)::text,'|' order by a.course_id,a.quiz_id,a.student_id) from learning_quiz_attempt a where a.school_id=?),'')||'/'||
                  coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from audit_event a where a.school_id=?),''))
                """)){
                for(int i=1;i<=4;i++)p.setObject(i,f.school());
                try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getString(1);}
            }
        }
    }
    private static void await(long pid,String marker)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var c=db()){
            while(System.nanoTime()<deadline){
                if(count(c,"select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+marker+"%")>0)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("Expected exact synthetic quiz read wait");
    }
    private static UUID id(long n){return new UUID(0xa683000000004000L,0x8000000000000000L+n);}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void scope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        execute(c,"select set_config('eduverse.school_id',?,true)",school.toString());
    }
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static void update(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);assertThat(p.executeUpdate()).isOne();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }
}
