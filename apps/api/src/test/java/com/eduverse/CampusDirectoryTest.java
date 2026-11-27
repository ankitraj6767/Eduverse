package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(CampusDirectoryTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CampusDirectoryTest {
    private static final UUID A=id(1),B=id(2),OFF=id(3),ROLE_R=id(4),ROLE_M=id(5),ROLE_T=id(6);
    private static final UUID SHARED=id(7),FOREIGN=id(8),WAITING=id(9),ROUTE=id(10),RACE=id(11);
    private static final String READER="campus-fixture-reader",MANAGER="campus-fixture-manager",BYSTANDER="campus-fixture-transport";
    private static final String LOCKED="campus-fixture-locked-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder fixtureDecoder() {return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @BeforeAll void seed()throws Exception {
        for(var school:new UUID[]{A,B,OFF}) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','campus-fixture-%s','Synthetic campus school','#164E63','Asia/Kolkata','en-IN',true)
                """.formatted(school,school.toString().substring(34)),school);
            for(var actor:new String[]{READER,MANAGER,BYSTANDER,LOCKED})
                execute("insert into school_membership(school_id,subject) values ('%s','%s')".formatted(school,actor),school);
            role(school,ROLE_R,"Synthetic reader","campuses.directory.read",READER);
            role(school,ROLE_M,"Synthetic manager","campuses.directory.manage",MANAGER,LOCKED);
            role(school,ROLE_T,"Synthetic transport","transport.routes.read",BYSTANDER);
        }
        for(var school:new UUID[]{A,B}) setEnabled(school,true);
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','transport',true,1)"
            .formatted(OFF),OFF);
        execute("insert into transport_route(school_id,id,code,label,state) values ('%s','%s','CANARY','Synthetic transport canary','PUBLISHED')"
            .formatted(OFF,ROUTE),OFF);
        insert(A,SHARED,"SHARED","North Campus");
        insert(A,WAITING,"WAITING","Review Campus");
        insert(B,SHARED,"SHARED","South Campus");
        insert(B,FOREIGN,"FOREIGN","Other Campus");
        insert(A,RACE,"RACE","Concurrent Campus");
    }

    @Test void optingInNeitherAssignsDataNorChangesExistingPublicOrTransportProjection()throws Exception {
        var root=root(OFF);
        String brand="/api/v1/public/schools/campus-fixture-"+OFF.toString().substring(34);
        String route="/api/v1/schools/"+OFF+"/transport/routes/"+ROUTE;
        req(get(root+"/capabilities"),READER).andExpect(status().isForbidden());
        req(post(root),MANAGER,"{\"code\":\"NOPE\",\"label\":\"No campus yet\"}").andExpect(status().isForbidden());
        var brandBefore=body(mvc.perform(get(brand)).andExpect(status().isOk()));
        var routeBefore=body(req(get(route),BYSTANDER).andExpect(status().isOk()));
        try {
            setEnabled(OFF,true);
            req(get(root+"/capabilities"),READER).andExpect(status().isOk()).andExpect(jsonPath("$.canRead").value(true));
            req(get(root),READER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            req(get(root+"/capabilities"),BYSTANDER).andExpect(status().isForbidden());
            assertThat(body(req(get(route),BYSTANDER).andExpect(status().isOk()))).isEqualTo(routeBefore);
            assertThat(body(mvc.perform(get(brand)).andExpect(status().isOk()))).isEqualTo(brandBefore);
            assertThat(audits(OFF)).isZero();
        } finally {setEnabled(OFF,false);}
        req(get(root),READER).andExpect(status().isForbidden());
    }

    @Test void independentPrivilegesAndExactTenantCompositeScope()throws Exception {
        String a=root(A),b=root(B);
        mvc.perform(get(a)).andExpect(status().isUnauthorized());
        req(get(a+"/capabilities"),READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().json("{\"canRead\":true,\"canManage\":false}",true));
        req(get(a+"/capabilities"),MANAGER).andExpect(status().isOk())
            .andExpect(content().json("{\"canRead\":false,\"canManage\":true}",true));
        req(get(a),MANAGER).andExpect(status().isForbidden());
        req(get(a+"/"+SHARED),MANAGER).andExpect(status().isForbidden());
        req(post(a),READER,"{\"code\":\"NOPE\",\"label\":\"No campus\"}").andExpect(status().isForbidden());
        req(get(a+"/"+SHARED),READER).andExpect(status().isOk()).andExpect(jsonPath("$.label").value("North Campus"));
        req(get(b+"/"+SHARED),READER).andExpect(status().isOk()).andExpect(jsonPath("$.label").value("South Campus"));
        req(get(a+"/"+FOREIGN),READER).andExpect(status().isNotFound());
        req(put(a+"/"+FOREIGN+"/retirement"),MANAGER,"{\"expectedRevision\":0}").andExpect(status().isNotFound());
        req(get(b).param("limit","1").param("after","00000000-0000-0000-0000-000000000000"),READER)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(SHARED.toString()));
        req(get(b).param("limit","1").param("after",SHARED.toString()),READER)
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(FOREIGN.toString()));
    }

    @Test void canonicalCreateExactCasNoOpAndTerminalHistoryHaveOnlyAcceptedAudits()throws Exception {
        String root=root(A);
        var create=body(req(post(root),MANAGER,"{\"code\":\" cedar_02 \",\"label\":\" Cafe\u0301 West \"}")
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")));
        String campus=create.get("id").asText();String exact=root+"/"+campus;
        assertThat(create.size()).isEqualTo(2);
        assertThat(create.get("revision").asLong()).isZero();
        var row=body(req(get(exact),READER).andExpect(status().isOk()));
        assertThat(row.get("code").asText()).isEqualTo("CEDAR_02");
        assertThat(row.get("label").asText()).isEqualTo("Café West");
        assertThat(row.get("state").asText()).isEqualTo("ACTIVE");
        req(post(root),MANAGER,"{\"code\":\"CEDAR_02\",\"label\":\"Different\"}").andExpect(status().isConflict());
        req(put(exact+"/label"),MANAGER,"{\"label\":\"Café West\",\"expectedRevision\":1}").andExpect(status().isConflict());
        req(put(exact+"/label"),MANAGER,"{\"label\":\"Café West\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        req(put(exact+"/label"),MANAGER,"{\"label\":\"West Campus\",\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        req(put(exact+"/retirement"),MANAGER,"{\"expectedRevision\":0}").andExpect(status().isConflict());
        req(put(exact+"/retirement"),MANAGER,"{\"expectedRevision\":1}").andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(2));
        req(put(exact+"/retirement"),MANAGER,"{\"expectedRevision\":2}").andExpect(status().isConflict());
        req(put(exact+"/label"),MANAGER,"{\"label\":\"New label\",\"expectedRevision\":2}").andExpect(status().isConflict());
        req(post(root),MANAGER,"{\"code\":\"cedar_02\",\"label\":\"Reused code\"}").andExpect(status().isConflict());
        req(get(exact),READER).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RETIRED"))
            .andExpect(jsonPath("$.label").value("West Campus"));
        assertThat(count("select count(*) from audit_event where school_id=? and resource_id=? and action in "
            +"('campus.created','campus.label.updated','campus.retired')",A,UUID.fromString(campus))).isEqualTo(3);
        assertThatThrownBy(()->appUpdate(A,"update school_campus set state='ACTIVE',revision=revision+1 where id='"+campus+"'"))
            .isInstanceOf(java.sql.SQLException.class).hasMessageContaining("campus transition");
        assertThatThrownBy(()->appUpdate(A,"update school_campus set code='NEW_CODE' where id='"+campus+"'"))
            .isInstanceOf(java.sql.SQLException.class).hasMessageContaining("permission denied");
    }

    @Test void strictInputAndRealWaitReproveAuthorityBeforeWrite()throws Exception {
        String exact=root(A)+"/"+WAITING;
        for(var invalid:new String[]{"{\"expectedRevision\":0,\"expectedRevision\":0}",
             "{\"expectedRevision\":0.0}","{\"expectedRevision\":\"0\"}","{\"expectedRevision\":0,\"state\":\"ACTIVE\"}",
             "{\"expectedRevision\":9007199254740992}","{\"expectedRevision\":-0}","{\"expectedRevision\":0} {}"})
            req(put(exact+"/retirement"),MANAGER,invalid).andExpect(status().isBadRequest());
        req(post(root(A)),MANAGER,"{\"code\":\"ß\",\"label\":\"No folding\"}").andExpect(status().isBadRequest());
        req(post(root(A)),MANAGER,"{\"code\":\"HTML\",\"label\":\"<em>test</em>\"}").andExpect(status().isBadRequest());
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()) {
            blocker.setAutoCommit(false);
            int pid;
            try(var s=blocker.createStatement();var r=s.executeQuery("select pg_backend_pid()")) {r.next();pid=r.getInt(1);}
            try(var p=blocker.prepareStatement("select id from school_campus where school_id=? and id=? for update")) {
                p.setObject(1,A);p.setObject(2,WAITING);
                try(var r=p.executeQuery()){assertThat(r.next()).isTrue();}
            }
            var pending=pool.submit(()->req(put(exact+"/label"),LOCKED,"{\"label\":\"Never committed\",\"expectedRevision\":0}")
                .andReturn().getResponse().getStatus());
            try {
                awaitLock(pid);
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(A,LOCKED,ROLE_M),A);
            } finally {blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        req(get(exact),READER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.label").value("Review Campus"));
        assertThat(count("select count(*) from audit_event where school_id=? and resource_id=?",A,WAITING)).isZero();
    }

    @Test void concurrentEditsOfOneRevisionHaveOneWinnerAndOneAudit()throws Exception {
        String exact=root(A)+"/"+RACE;
        try(var pool=Executors.newFixedThreadPool(2)){
            var start=new CountDownLatch(1);
            var one=pool.submit(()->{start.await();return renameAtZero(exact,"First Campus");});
            var two=pool.submit(()->{start.await();return renameAtZero(exact,"Second Campus");});
            start.countDown();
            assertThat(new Integer[]{one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS)})
                .containsExactlyInAnyOrder(200,409);
        }
        req(get(exact),READER).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(count("select count(*) from audit_event where school_id=? and resource_id=? and action='campus.label.updated'",A,RACE))
            .isEqualTo(1);
    }

    private int renameAtZero(String exact,String label)throws Exception{
        return req(put(exact+"/label"),MANAGER,"{\"label\":\""+label+"\",\"expectedRevision\":0}")
            .andReturn().getResponse().getStatus();
    }

    private static UUID id(int n){return UUID.fromString("d112c05a-a2c0-44cf-a200-%012d".formatted(n));}
    private static String root(UUID school){return "/api/v1/schools/"+school+"/campuses";}
    private JsonNode body(ResultActions response)throws Exception{return json.readTree(response.andReturn().getResponse().getContentAsByteArray());}
    private ResultActions req(MockHttpServletRequestBuilder r,String actor)throws Exception{return req(r,actor,null);}
    private ResultActions req(MockHttpServletRequestBuilder r,String actor,String body)throws Exception {
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(actor))));
    }
    private static void setEnabled(UUID school,boolean enabled)throws Exception {
        execute("""
            insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','campuses',%s,1)
            on conflict(school_id,module_key) do update set enabled=excluded.enabled,revision=school_module_setting.revision+1
            """.formatted(school,enabled),school);
    }
    private static void role(UUID school,UUID role,String label,String permission,String... actors)throws Exception {
        execute("insert into school_role(school_id,id,label) values ('%s','%s','%s'); insert into role_permission values ('%s','%s','%s')"
            .formatted(school,role,label,school,role,permission),school);
        for(var actor:actors) execute("insert into membership_role values ('%s','%s','%s')".formatted(school,actor,role),school);
    }
    private static void insert(UUID school,UUID campus,String code,String label)throws Exception {
        execute("insert into school_campus(school_id,id,code,label) values ('%s','%s','%s','%s')".formatted(school,campus,code,label),school);
    }
    private static long audits(UUID school)throws Exception {
        return count("select count(*) from audit_event where school_id=? and resource_id<>? and action like 'campus.%'",school,school);
    }
    private static void awaitLock(int pid)throws Exception {
        var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=fixture();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity where datname=current_database() and wait_event_type='Lock'
                and query ilike '%school_campus%' and query ilike '%for update%' and ?=any(pg_blocking_pids(pid)))
            """)) {
            p.setInt(1,pid);
            while(System.nanoTime()<until) {
                try(var r=p.executeQuery()){if(r.next()&&r.getBoolean(1))return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected exact campus write blocked by fixture row");
    }
    private static long count(String sql,UUID one,UUID two)throws Exception {
        try(var c=fixture();var p=c.prepareStatement(sql)){
            p.setObject(1,one);p.setObject(2,two);
            try(var r=p.executeQuery()){r.next();return r.getLong(1);}
        }
    }
    private static void execute(String sql,UUID school)throws Exception {
        try(var c=fixture();var s=c.createStatement()){
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+school+"',true)");
            s.execute(sql);c.commit();
        }
    }
    private static long appCount(UUID school,UUID campus)throws Exception{
        try(var c=appConnection();var p=c.prepareStatement("select count(*) from school_campus where id=?")){
            c.setAutoCommit(false);
            if(school!=null)try(var s=c.createStatement()){s.execute("select set_config('eduverse.school_id','"+school+"',true)");}
            p.setObject(1,campus);
            try(var r=p.executeQuery()){r.next();return r.getLong(1);}
        }
    }
    private static Connection appConnection()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));
    }
    private static void appUpdate(UUID school,String sql)throws Exception {
        try(var c=appConnection();var s=c.createStatement()){
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+school+"',true)");
            s.execute(sql);
            c.rollback();
        }
    }
    private static Connection fixture()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
