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
@Import(StaffFollowupsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffFollowupsTest {
    static final UUID PRIVATE=id(1),OTHER=id(2),OFF=id(3),DATES=id(4),RACE=id(5),REVOKE=id(6),DISABLE=id(7),ROLE=id(8);
    static final String ACTOR="synthetic-followup-staff",PEER="synthetic-followup-peer",MANAGER="synthetic-unrelated-manager";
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
                values('%s','followups-%s','Synthetic follow-up school','#164E63','%s','en-IN',false)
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
    void independentModuleActorTenantAndDatabasePolicies()throws Exception{
        mvc.perform(get(path(PRIVATE)+"/capabilities")).andExpect(status().isUnauthorized());
        req(get(path(OFF)+"/capabilities"),ACTOR,null).andExpect(status().isForbidden());
        req(get(mine(PRIVATE)),MANAGER,null).andExpect(status().isForbidden());
        var day=day(PRIVATE);
        var input=createBody(id(10),day,day,ZONE);
        var task=created(PRIVATE,ACTOR,input);
        var ownId=task.get("id").asText();
        assertThat(fields(task)).containsExactlyInAnyOrder("id","kind","priority","dueOn","timezone","state","revision");
        assertThat(task.get("state").asText()).isEqualTo("OPEN");
        assertThat(task.get("timezone").asText()).isEqualTo(ZONE);
        req(get(mine(PRIVATE)+"/"+ownId),PEER,null).andExpect(status().isNotFound());
        req(put(mine(PRIVATE)+"/"+ownId+"/state"),PEER,finishBody(1,"COMPLETED")).andExpect(status().isNotFound());
        req(get(mine(OTHER)+"/"+ownId),ACTOR,null).andExpect(status().isNotFound());
        req(get(mine(PRIVATE)),PEER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        // The same operation UUID is independent across exact owners and schools.
        assertThat(created(PRIVATE,PEER,input).get("id").asText()).isNotEqualTo(ownId);
        var otherDay=day(OTHER);
        assertThat(created(OTHER,ACTOR,createBody(id(10),otherDay,otherDay,ZONE)).get("id").asText()).isNotEqualTo(ownId);
        try(var c=runtime();var statement=c.createStatement()){
            c.setAutoCommit(false);
            statement.execute("select set_config('eduverse.school_id','%s',true),set_config('eduverse.staff_followup_actor','%s',true)"
                .formatted(PRIVATE,PEER));
            try(var rows=statement.executeQuery("select count(*) from school_staff_followup where id='"+ownId+"'")){
                assertThat(rows.next()).isTrue();assertThat(rows.getLong(1)).isZero();
            }
            c.rollback();
        }
        assertThat(auditCount(PRIVATE)).isEqualTo(2);
        assertThat(auditCount(OTHER)).isOne();
    }

    @Test
    void dateZoneBoundsIdempotencyAndNoTypedFields()throws Exception{
        var capability=body(req(get(path(DATES)+"/capabilities"),ACTOR,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(fields(capability)).containsExactlyInAnyOrder("schoolToday","timezone","latestDueOn");
        var day=LocalDate.parse(capability.get("schoolToday").asText());
        assertThat(capability.get("latestDueOn").asText()).isEqualTo(day.plusDays(90).toString());
        assertThat(capability.get("timezone").asText()).isEqualTo(ZONE);
        String body=createBody(id(20),day.plusDays(90),day,ZONE);
        for(String bad:List.of(body.replace("\"NORMAL\"","\"NORMAL\",\"priority\":\"HIGH\""),
            body.replace("\"NORMAL\"","\"NORMAL\",\"title\":\"unexpected\""),body+" {}", "null",
            body.replace("\"NORMAL\"","true"),body.replace("\"NORMAL\"","\"URGENT\""),
            body.replace(id(20).toString(),"0-0-0-0-1"),body.replace("Asia/Kolkata","Not/A/Timezone")))
            req(post(mine(DATES)),ACTOR,bad).andExpect(status().isBadRequest());
        for(String mismatch:List.of(createBody(id(21),day,day.minusDays(1),ZONE),createBody(id(22),day,day,"UTC"),
            createBody(id(23),day.minusDays(1),day,ZONE),createBody(id(24),day.plusDays(91),day,ZONE)))
            req(post(mine(DATES)),ACTOR,mismatch).andExpect(status().isConflict());
        assertThat(auditCount(DATES)).isZero();

        String id=created(DATES,ACTOR,body).get("id").asText();
        req(put(mine(DATES)+"/"+id+"/state"),ACTOR,finishBody(1,"COMPLETED")).andExpect(status().isOk());
        execute("update school set timezone='UTC' where id='"+DATES+"'");
        req(post(mine(DATES)),ACTOR,body).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(id)).andExpect(jsonPath("$.state").value("COMPLETED"))
            .andExpect(jsonPath("$.timezone").value(ZONE)).andExpect(jsonPath("$.dueOn").value(day.plusDays(90).toString()));
        req(post(mine(DATES)),ACTOR,body.replace("\"NORMAL\"","\"HIGH\"")).andExpect(status().isConflict());
        req(post(mine(DATES)),ACTOR,createBody(StaffFollowupsTest.id(25),day,day,ZONE)).andExpect(status().isConflict());
        assertThat(auditCount(DATES)).isEqualTo(2);
    }

    @Test
    void concurrentSameOperationAndTerminalCasOrderedPagingAndNoReopen()throws Exception{
        var day=day(RACE);
        var input=createBody(id(30),day,day,ZONE);
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var a=pool.submit(()->{gate(go);return code(req(post(mine(RACE)),ACTOR,input));});
            var b=pool.submit(()->{gate(go);return code(req(post(mine(RACE)),ACTOR,input));});
            go.countDown();
            assertThat(List.of(a.get(12,TimeUnit.SECONDS),b.get(12,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,201);
        }
        var row=body(req(post(mine(RACE)),ACTOR,input).andExpect(status().isOk()));
        var item=row.get("id").asText();
        created(RACE,ACTOR,createBody(id(31),day,day,ZONE));
        created(RACE,ACTOR,createBody(id(32),day.plusDays(1),day,ZONE));
        var first=body(req(get(mine(RACE)).param("limit","1"),ACTOR,null).andExpect(status().isOk())).get(0);
        req(get(mine(RACE)).param("afterId",first.get("id").asText()),ACTOR,null).andExpect(status().isBadRequest());
        req(get(mine(RACE)).param("afterDueOn",first.get("dueOn").asText()).param("afterId",first.get("id").asText()),ACTOR,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[1].dueOn").value(day.plusDays(1).toString()));
        String state=mine(RACE)+"/"+item+"/state";
        for(var payload:List.of("{\"expectedRevision\":2,\"expectedRevision\":1,\"state\":\"COMPLETED\"}",
            "{\"expectedRevision\":1.0,\"state\":\"COMPLETED\"}","{\"expectedRevision\":\"1\",\"state\":\"COMPLETED\"}",
            "{\"expectedRevision\":1,\"state\":\"COMPLETED\",\"note\":\"unsupported\"}",finishBody(1,"OPEN")))
            req(put(state),ACTOR,payload).andExpect(status().isBadRequest());
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var a=pool.submit(()->{gate(go);return code(req(put(state),ACTOR,finishBody(1,"COMPLETED")));});
            var b=pool.submit(()->{gate(go);return code(req(put(state),ACTOR,finishBody(1,"DISMISSED")));});
            go.countDown();
            assertThat(List.of(a.get(12,TimeUnit.SECONDS),b.get(12,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        req(put(state),ACTOR,finishBody(2,"DISMISSED")).andExpect(status().isConflict());
        req(get(mine(RACE)).param("state","OPEN"),ACTOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        assertThat(auditCount(RACE)).isEqualTo(4);
        try(var c=runtime();var statement=c.createStatement()){
            c.setAutoCommit(false);
            statement.execute("select set_config('eduverse.school_id','%s',true),set_config('eduverse.staff_followup_actor','%s',true)"
                .formatted(RACE,ACTOR));
            assertThatThrownBy(()->statement.executeUpdate("update school_staff_followup set state='OPEN',revision=1 where id='"+item+"'"))
                .isInstanceOfSatisfying(SQLException.class,err->assertThat(err.getSQLState()).isEqualTo("23514"));
            c.rollback();
        }
    }

    @Test
    void revokedActorWhileWaitingCannotFinishOrReplay()throws Exception{
        var day=day(REVOKE);
        var input=createBody(id(40),day,day,ZONE);
        var item=created(REVOKE,ACTOR,input).get("id").asText();
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var s=blocker.createStatement()){
                s.execute("select id from school_staff_followup where school_id='%s' and id='%s' for update".formatted(REVOKE,item));
            }
            var state=mine(REVOKE)+"/"+item+"/state";
            var pending=pool.submit(()->code(req(put(state),ACTOR,finishBody(1,"COMPLETED"))));
            try{
                assertWaiting("school_staff_followup","for update");
                execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(REVOKE,ACTOR));
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        req(post(mine(REVOKE)),ACTOR,input).andExpect(status().isForbidden());
        assertThat(auditCount(REVOKE)).isOne();
    }

    @Test
    void moduleDisabledWhileWaitingCannotAcceptCreation()throws Exception{
        var day=day(DISABLE);
        var input=createBody(id(50),day,day,ZONE);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var s=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                s.setString(1,"eduverse:school-module:"+DISABLE+":staff_followups");s.executeQuery().close();
            }
            var pending=pool.submit(()->code(req(post(mine(DISABLE)),ACTOR,input)));
            try{
                assertWaiting("module_lock","advisory");
                try(var s=blocker.createStatement()){
                    s.executeUpdate("update school_module_setting set enabled=false,revision=2 where school_id='"+DISABLE+"' and module_key='staff_followups'");
                }
            }finally{blocker.commit();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(auditCount(DISABLE)).isZero();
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
    private static UUID id(int tail){return UUID.fromString("aa900000-0000-0000-0000-%012x".formatted(tail));}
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
