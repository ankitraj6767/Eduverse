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
@Import(HomeworkFeedbackAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class HomeworkFeedbackAuthorityTest {
    static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SUBJECT=id(5),WORK=id(6),STUDENT=id(7),OTHER=id(8);
    static final String TEACHER="synthetic-feedback-teacher", LEARNER="synthetic-feedback-learner", PEER="synthetic-feedback-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic homework create identities");};}}
    record Fixture(UUID school,UUID role){
        String path(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/homework/"+WORK+"/submissions/"+STUDENT+"/feedback";}
    }

    @Test void exactExistingAssignedFeedbackDraftReleaseAndWithdrawalPreserveScope()throws Exception{
        var f=fixture();var peer=fixture();var peerBefore=stored(peer);
        action(f,"grade",0).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.submissionRevision").value(2))
            .andExpect(jsonPath("$.score").value(8)).andExpect(jsonPath("$.maxScore").value(10))
            .andExpect(jsonPath("$.comment").value("Synthetic feedback")).andExpect(jsonPath("$.published").value(false));
        action(f,"release",1).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.published").value(true));
        action(f,"withdraw",2).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3)).andExpect(jsonPath("$.published").value(false));
        var before=stored(f);
        action(f,"release",2).andExpect(status().isConflict());
        mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(LEARNER)))).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=?",f.school(),TEACHER,WORK,STUDENT)).isEqualTo(3);}
    }

    @Test void realReadFeedbackTableWaitReprovesGrantBeforeReceiptOrAbsence()throws Exception{
        for(boolean hasFeedback:List.of(false,true)){
            var f=fixture();if(hasFeedback)action(f,"grade",0).andExpect(status().isOk());
            var peer=fixture();var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table homework_feedback in access exclusive mode");
                var pending=pool.submit(()->mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(TEACHER)))).andReturn().getResponse());
                try{
                    await(observer,pid,"%select submission_revision,score,max_score%",pending);
                    try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.submissions.read'",f.school(),f.role());}
                }finally{blocker.rollback();}
                denied(pending.get(25,TimeUnit.SECONDS));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void realAuditWaitLateScopeLossRollsBackInitialGradeRegradeReleaseAndWithdrawal()throws Exception{
        for(String step:List.of("grade","regrade","release","withdraw")){
            var f=fixture();var peer=fixture();var peerBefore=stored(peer);
            int revision=0;
            if(!step.equals("grade")){action(f,"grade",0).andExpect(status().isOk());revision=1;}
            if(step.equals("withdraw")){action(f,"release",1).andExpect(status().isOk());revision=2;}
            final int expected=revision;
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->action(f,step,expected).andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(step){
                            case "grade" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.submissions.grade'",f.school(),f.role());
                            case "regrade" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.read'",f.school(),f.role());
                            case "release" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,TEACHER);
                            case "withdraw" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                            default -> throw new AssertionError(step);
                        }
                    }
                }finally{blocker.rollback();}
                denied(pending.get(25,TimeUnit.SECONDS));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions action(Fixture f,String action,int expected)throws Exception{
        boolean grade=action.equals("grade")||action.equals("regrade");
        var request=put(f.path()+(grade?"":"/publication")).with(jwt().jwt(j->j.subject(TEACHER))).contentType("application/json");
        return mvc.perform(request.content(json.writeValueAsString(grade?
            Map.of("submissionRevision",2,"expectedRevision",expected,"score",8,"maxScore",10,"comment","  Synthetic feedback  "):
            Map.of("expectedRevision",expected,"published",action.equals("release")))));
    }
    private void denied(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getStatus()).isEqualTo(403);
        assertThat(response.getHeader("Cache-Control")).contains("no-store");
        assertThat(response.getContentAsString()).doesNotContain("Synthetic feedback","Synthetic answer");
    }

    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework feedback','#164E63','UTC','en-IN',false)",school,"synth-feedback-"+school);
            UUID role=grant(c,school,TEACHER,"academics.assignments.read","academics.submissions.read","academics.submissions.grade");
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,LEARNER,school,PEER);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,TEACHER);
            exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision) values (?,?,?,?,?,?,'Synthetic work','Synthetic instructions',date '2032-01-15',true,1)",school,YEAR,CLASS,TERM,SUBJECT,WORK);
            for(UUID id:List.of(STUDENT,OTHER)){
                exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,id,id.equals(STUDENT)?"SYN-A":"SYN-B");
                exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,id,CLASS);
                exec(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,id,id.equals(STUDENT)?LEARNER:PEER);
                exec(c,"insert into homework_submission(school_id,homework_id,student_id,answer,revision) values (?,?,?,'Synthetic answer',2)",school,WORK,id);
            }
            c.commit();return new Fixture(school,role);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected homework feedback wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("class_homework","homework_submission","homework_feedback","student_placement","student_account","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1700000-0000-4000-8000-%012d".formatted(n));}
}
