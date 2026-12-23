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
@Import(ManualPlacementReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ManualPlacementReadAuthorityTest {
    static final UUID YEAR=id(1),KNOWN=id(2),UNKNOWN=id(3),OTHER_CLASS=id(4),LEARNER=id(5),SIBLING=id(6);
    static final String MANAGER="synthetic-placement-read-manager",READER="synthetic-placement-read-reader",PEER="synthetic-placement-read-peer",MANAGE_ONLY="synthetic-placement-read-manager-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic placement read identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(UUID student){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/students/"+student+"/placement";}
        String history(UUID student){return "/api/v1/schools/"+school+"/students/"+student+"/placements";}
    }

    @Test void exactKnownPlacementObservationDoesNotClaimReservationOrCausation()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        place(peer,LEARNER,KNOWN,PEER).andExpect(status().isOk());
        var prior=stored(f);var peerBefore=stored(peer);
        review(f,LEARNER,KNOWN,MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString()))
            .andExpect(jsonPath("$.studentId").value(LEARNER.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(KNOWN.toString()))
            .andExpect(jsonPath("$.yearLabel").value("Synthetic academic year"))
            .andExpect(jsonPath("$.startsOn").value("2032-01-01"))
            .andExpect(jsonPath("$.endsOn").value("2032-12-31"))
            .andExpect(jsonPath("$.classLabel").value("Synthetic existing class"))
            .andExpect(jsonPath("$.section").value("A"))
            .andExpect(jsonPath("$.observation").value("ABSENT_AT_REVIEW"));
        observe(f,LEARNER,KNOWN,MANAGER).andExpect(status().isNotFound()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(prior);
        assertOriginalPlacementReceipt(place(f,LEARNER,KNOWN,MANAGER));
        var recorded=stored(f);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='academic.student.placed' and resource_id=? and target_resource_id=?",
                f.school(),MANAGER,LEARNER,KNOWN)).isEqualTo(1);
        }
        review(f,LEARNER,KNOWN,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.observation").value("SAME_CLASS_RECORDED"));
        observe(f,LEARNER,KNOWN,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.studentId").value(LEARNER.toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(KNOWN.toString()));
        review(f,LEARNER,OTHER_CLASS,MANAGER).andExpect(status().isConflict()).andExpect(content().string(""));
        observe(f,LEARNER,OTHER_CLASS,MANAGER).andExpect(status().isConflict()).andExpect(content().string(""));
        review(f,SIBLING,KNOWN,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.observation").value("ABSENT_AT_REVIEW"));
        history(f,LEARNER,READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].classId").value(KNOWN.toString()))
            .andExpect(jsonPath("$[0].yearLabel").value("Synthetic academic year"));
        history(f,SIBLING,READER).andExpect(status().isOk()).andExpect(content().json("[]"));
        history(peer,LEARNER,MANAGER).andExpect(status().isForbidden());
        assertOriginalPlacementReceipt(place(f,LEARNER,KNOWN,MANAGER));
        place(f,LEARNER,OTHER_CLASS,MANAGER).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(recorded);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void historyRemainsNewestFirstAndCappedAtOneHundred()throws Exception{
        var f=fixture(MANAGER);
        try(var c=db()){
            c.setAutoCommit(false);
            for(int n=0;n<101;n++){
                UUID year=UUID.randomUUID(),classId=UUID.randomUUID();
                java.time.LocalDate day=java.time.LocalDate.of(1900+n,1,1);
                exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",f.school(),year,"Synthetic year "+n,day,day.plusDays(1));
                exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",f.school(),year,classId);
                exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",f.school(),year,LEARNER,classId);
            }
            c.commit();
        }
        var before=stored(f);
        history(f,LEARNER,READER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(100))
            .andExpect(jsonPath("$[0].yearLabel").value("Synthetic year 100"))
            .andExpect(jsonPath("$[99].yearLabel").value("Synthetic year 1"));
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void exactGrantsScopeAndStrictInputDoNotObtainOtherLearnerOrClass()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        review(f,LEARNER,KNOWN,READER).andExpect(status().isForbidden());
        review(f,LEARNER,KNOWN,MANAGE_ONLY).andExpect(status().isForbidden());
        history(f,LEARNER,MANAGE_ONLY).andExpect(status().isForbidden());
        history(f,UNKNOWN,MANAGER).andExpect(status().isNotFound());
        review(f,UNKNOWN,KNOWN,MANAGER).andExpect(status().isNotFound());
        review(f,LEARNER,UNKNOWN,MANAGER).andExpect(status().isNotFound());
        String path=f.path(LEARNER)+"/review";
        mvc.perform(post(path+"?extra=1").with(auth(MANAGER)).contentType("application/json").content(input(KNOWN))).andExpect(status().isBadRequest());
        mvc.perform(post(path).param("extra","1").with(auth(MANAGER)).contentType("application/json").content(input(KNOWN))).andExpect(status().isBadRequest());
        for(String bad:List.of("{}",input(KNOWN)+" {}",input(KNOWN).replace("}",",\"classId\":\""+KNOWN+"\"}"),
            input(KNOWN).replace("}",",\"extra\":true}"))){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void actualHistoryAndKnownPairRelationOrCatalogueWaitLateRoleLossDenyWithoutDisclosure()throws Exception{
        for(String gate:List.of("history","missing","catalogue","review","observe")){
            var f=fixture(MANAGER);
            place(f,LEARNER,KNOWN,MANAGER).andExpect(status().isOk());
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("catalogue")){
                    marker="%academic_catalogue_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:academic-catalogue:"+f.school());
                }else{
                    String relation=gate.equals("missing")?"student":"student_placement";
                    marker=gate.equals("missing")?"%from student%":gate.equals("history")?"%from student_placement%":"%from academic_year%";
                    exec(blocker,"lock table "+relation+" in access exclusive mode");
                }
                var pending=pool.submit(()->(switch(gate){
                    case "history" -> history(f,LEARNER,MANAGER);
                    case "missing" -> history(f,UNKNOWN,MANAGER);
                    case "observe" -> observe(f,LEARNER,KNOWN,MANAGER);
                    default -> review(f,LEARNER,KNOWN,MANAGER);
                }).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        if(gate.equals("observe"))exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                        else exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),
                            gate.equals("history")||gate.equals("missing")?"academics.read":"academics.manage");
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private static void assertOriginalPlacementReceipt(ResultActions action)throws Exception{
        var response=action.andExpect(status().isOk()).andExpect(content().contentTypeCompatibleWith("application/json"))
            .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.studentId").value(LEARNER.toString()))
            .andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(KNOWN.toString()))
            .andReturn().getResponse();
        assertThat(response.getHeaders("Cache-Control")).hasSize(1);
        assertThat(response.getHeader("Cache-Control")).isIn("no-store","no-cache, no-store, max-age=0, must-revalidate");
        assertThat(response.getHeader("Content-Range")).isNull();
        assertThat(response.getHeader("Age")).isNull();
    }

    private ResultActions review(Fixture f,UUID student,UUID classId,String actor)throws Exception{
        return mvc.perform(post(f.path(student)+"/review").with(auth(actor)).contentType("application/json").content(input(classId)));
    }
    private ResultActions observe(Fixture f,UUID student,UUID classId,String actor)throws Exception{
        return mvc.perform(post(f.path(student)+"/recorded-observation").with(auth(actor)).contentType("application/json").content(input(classId)));
    }
    private ResultActions place(Fixture f,UUID student,UUID classId,String actor)throws Exception{
        return mvc.perform(put(f.path(student)).with(auth(actor)).contentType("application/json").content(input(classId)));
    }
    private ResultActions history(Fixture f,UUID student,String actor)throws Exception{
        return mvc.perform(get(f.history(student)).with(auth(actor)));
    }
    private String input(UUID classId)throws Exception{return json.writeValueAsString(Map.of("classId",classId.toString()));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected placement read wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID(),manageOnlyRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic placement read','#164E63','UTC','en-IN',false)",school,"synth-place-read-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,MANAGE_ONLY);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic manage only')",school,role,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage'),(?,?,'academics.read'),(?,?,'students.read'),(?,?,'academics.read'),(?,?,'students.read'),(?,?,'academics.manage')",school,role,school,role,school,role,school,readerRole,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole,school,MANAGE_ONLY,manageOnlyRole);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic academic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic existing class','A')",school,YEAR,KNOWN);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic alternative','B')",school,YEAR,OTHER_CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-ONE','Synthetic learner'),(?,?,'SYN-TWO','Synthetic sibling')",school,LEARNER,school,SIBLING);
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("academic_year","academic_class","student","student_placement","student_promotion","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a17f0000-0000-4000-8000-%012d".formatted(n));}
}
