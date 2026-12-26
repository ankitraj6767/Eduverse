package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StaffFollowupRecordedObservationTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffFollowupRecordedObservationTest {
    static final UUID PRIVATE=id(1),OTHER=id(2),OFF=id(3),DATES=id(4),RACE=id(5),REVOKE=id(6),DISABLE=id(7),ROLE=id(8);
    static final String ACTOR="synthetic-followup-observation-staff",PEER="synthetic-followup-observation-peer",MANAGER="synthetic-unrelated-manager";
    static final String OWN="staff_followups.own", ZONE="Asia/Kolkata";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(PRIVATE,OTHER,OFF,DATES,RACE,REVOKE,DISABLE)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%s','followup-obs-%s','Synthetic follow-up school','#164E63','%s','en-IN',false)
                """.formatted(school,school.toString().substring(34),ZONE));
            if(!school.equals(OFF)) execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','staff_followups',true,1)
                """.formatted(school));
            for(String person:List.of(ACTOR,PEER,MANAGER))execute("""
                insert into school_membership(school_id,subject) values('%s','%s')
                """.formatted(school,person));
            grant(school,ROLE,OWN);
            assign(school,ROLE,ACTOR);
            assign(school,ROLE,PEER);
            grant(school,id(9),"operational_checklists.complete");
            assign(school,id(9),MANAGER);
        }
    }

    @Test
    void exactRecordedOperationObservesCurrentStateIncludingHistoricalClock()throws Exception{
        var d=day(PRIVATE);
        var input=createBody(id(10),d,d,ZONE);
        var row=created(PRIVATE,ACTOR,input);
        assertThat(body(req(post(observe(PRIVATE)),ACTOR,input).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(row);
        req(put(mine(PRIVATE)+"/"+row.get("id").asText()+"/state"),ACTOR,finishBody(1,"COMPLETED"))
            .andExpect(status().isOk());
        execute("update school set timezone='Pacific/Honolulu' where id='"+PRIVATE+"'");
        var recovered=body(req(post(observe(PRIVATE)),ACTOR,input).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(recovered)).containsExactlyInAnyOrder("id","kind","priority","dueOn","timezone","state","revision");
        assertThat(recovered.get("id")).isEqualTo(row.get("id"));
        assertThat(recovered.get("state").asText()).isEqualTo("COMPLETED");
        assertThat(recovered.get("revision").asLong()).isEqualTo(2);
        assertThat(recovered.get("timezone").asText()).isEqualTo(ZONE);
        assertThat(auditCount(PRIVATE)).isEqualTo(2);
        assertThat(count(PRIVATE)).isOne();
    }

    @Test
    void absentMismatchPeerAndForeignAreUnavailableWithoutAnyWrite()throws Exception{
        var d=day(OTHER);
        var input=createBody(id(11),d,d,ZONE);
        created(OTHER,ACTOR,input);
        for(String unavailable:List.of(createBody(id(12),d,d,ZONE),
                input.replace("CHECK_SHARED_EQUIPMENT","PREPARE_SHARED_MATERIALS"),input.replace("NORMAL","HIGH"),
                createBody(id(11),d.plusDays(1),d,ZONE),createBody(id(11),d,d.minusDays(1),ZONE),
                createBody(id(11),d,d,"Pacific/Honolulu"))) {
            req(post(observe(OTHER)),ACTOR,unavailable).andExpect(status().isNotFound());
        }
        req(post(observe(OTHER)),PEER,input).andExpect(status().isNotFound());
        req(post(observe(DATES)),ACTOR,input).andExpect(status().isNotFound());
        req(post(observe(OTHER)),MANAGER,input).andExpect(status().isForbidden());
        req(post(observe(OFF)),ACTOR,input).andExpect(status().isForbidden());
        req(post(observe(OTHER)),ACTOR,input.replace("\"operationId\":", "\"unexpected\":"))
            .andExpect(status().isBadRequest());
        assertThat(auditCount(OTHER)).isOne();
        assertThat(count(OTHER)).isOne();
        assertThat(auditCount(DATES)).isZero();
        assertThat(count(DATES)).isZero();
    }

    @Test
    void currentMembershipAfterOperationWaitPrecedesObservation()throws Exception{
        var d=day(REVOKE);
        var input=createBody(id(13),d,d,ZONE);
        created(REVOKE,ACTOR,input);
        var peer=created(REVOKE,PEER,input);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,REVOKE,id(13));
            var pending=pool.submit(()->code(req(post(observe(REVOKE)),ACTOR,input)));
            try{
                assertWaiting("followup_operation_lock","advisory");
                execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(REVOKE,ACTOR));
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(body(req(post(observe(REVOKE)),PEER,input).andExpect(status().isOk()))).isEqualTo(peer);
        assertThat(auditCount(REVOKE)).isEqualTo(2);
        assertThat(count(REVOKE)).isEqualTo(2);
    }

    @Test
    void observationWaitsForExistingOperationAndReturnsCommittedRow()throws Exception{
        var d=day(RACE);
        var op=id(14);
        var input=createBody(op,d,d,ZONE);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,RACE,op);
            var pending=pool.submit(()->body(req(post(observe(RACE)),ACTOR,input)
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))));
            var task=id(15);
            try{
                assertWaiting("followup_operation_lock","advisory");
                // Simulate a creator committing only its own synthetic record and audit under its operation lock.
                try(var s=blocker.createStatement()){
                    s.executeUpdate("insert into school_staff_followup(school_id,id,staff_subject,operation_id,kind,priority,due_on,created_school_day,timezone) "
                        +"values('%s','%s','%s','%s','CHECK_SHARED_EQUIPMENT','NORMAL','%s','%s','%s')".formatted(RACE,task,ACTOR,op,d,d,ZONE));
                    s.executeUpdate("insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at) "
                        +"values('%s','%s','%s','staff.followup.created','%s',clock_timestamp())".formatted(id(16),RACE,ACTOR,task));
                }
                blocker.commit();
            }finally{blocker.rollback();}
            var row=pending.get(10,TimeUnit.SECONDS);
            assertThat(row.get("id").asText()).isEqualTo(task.toString());
            assertThat(row.get("state").asText()).isEqualTo("OPEN");
        }
        assertThat(auditCount(RACE)).isOne();
        assertThat(count(RACE)).isOne();
    }

    private static String observe(UUID school){return mine(school)+"/creation-observation";}
    private static long count(UUID school)throws Exception{
        return scalar("select count(*) from school_staff_followup where school_id='"+school+"'");
    }
    private static void lock(Connection c,UUID school,UUID operation)throws Exception{
        try(var s=c.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
            s.setString(1,"eduverse:staff-followup:"+school+":"+ACTOR+":"+operation);
            s.executeQuery().close();
        }
    }

    private void assertWaiting(String name,String phase)throws Exception{
        var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        while(System.nanoTime()<until){
            if(scalar("""
                select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and wait_event_type='Lock'
                and query ilike '%%%s%%' and query ilike '%%%s%%'
                """.formatted(name,phase))>0)return;
            Thread.sleep(15);
        }
        throw new AssertionError("Expected exact database lock wait");
    }
    private JsonNode created(UUID school,String actor,String body)throws Exception{
        return body(req(post(mine(school)),actor,body).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")));
    }
    private LocalDate day(UUID school)throws Exception{return LocalDate.parse(body(req(get(path(school)+"/capabilities"),ACTOR,null)
        .andExpect(status().isOk())).get("schoolToday").asText());}
    private ResultActions req(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static int code(ResultActions result)throws Exception{return result.andReturn().getResponse().getStatus();}
    private static List<String> fields(JsonNode body){var names=new ArrayList<String>();body.fieldNames().forEachRemaining(names::add);return names;}
    private static String path(UUID school){return "/api/v1/schools/"+school+"/staff-followups";}
    private static String mine(UUID school){return path(school)+"/mine";}
    private static String createBody(UUID op,LocalDate due,LocalDate day,String zone){
        return """
            {"operationId":"%s","kind":"CHECK_SHARED_EQUIPMENT","priority":"NORMAL","dueOn":"%s",
             "expectedSchoolDay":"%s","expectedTimezone":"%s"}
            """.formatted(op,due,day,zone).strip();
    }
    private static String finishBody(int revision,String state){return "{\"expectedRevision\":"+revision+",\"state\":\""+state+"\"}";}
    private static UUID id(int tail){return UUID.fromString("b7d9e251-0000-0000-0000-%012x".formatted(tail));}
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(6,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate");}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static Connection runtime()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long auditCount(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action like 'staff.followup.%%'".formatted(school));
    }
    private static void grant(UUID school,UUID role,String permission)throws Exception{
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic %s')".formatted(school,role,role));
        execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
    private static void assign(UUID school,UUID role,String actor)throws Exception{
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
    }
}
