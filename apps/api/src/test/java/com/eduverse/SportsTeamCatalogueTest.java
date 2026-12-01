package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SportsTeamCatalogueTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SportsTeamCatalogueTest {
    private static final UUID A=id(1), B=id(2), OFF=id(3), PAGE=id(4);
    private static final UUID READ_ROLE=id(10), MANAGE_ROLE=id(11), MODULE_ROLE=id(12), NEARBY_ROLE=id(13);
    private static final String READER="sports-fixture-reader", MANAGER="sports-fixture-catalogue-manager";
    private static final String WRITE_ONLY="sports-fixture-no-read", MODULE_ADMIN="sports-fixture-module-admin";
    private static final String NEARBY="sports-fixture-other-school-function", WAITING="sports-fixture-waiting-manager";
    private static final String READ="sports.teams.read", MANAGE="sports.teams.manage";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder fixtureDecoder() { return token->{throw new JwtException("Synthetic injected principal only");}; }
    }

    @BeforeAll void seed()throws Exception {
        for (var school : List.of(A,B,OFF,PAGE)) {
            execute(school,"""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','sports-fixture-%s','Synthetic sports school','#164E63','Asia/Kolkata','en-IN',true)
                """.formatted(school,school.toString().substring(34)));
            for (var actor : List.of(READER,MANAGER,WRITE_ONLY,MODULE_ADMIN,NEARBY,WAITING))
                execute(school,"insert into school_membership(school_id,subject) values ('%s','%s')".formatted(school,actor));
            role(school,READ_ROLE,"Sports reader",READ,READER,MANAGER,WAITING);
            role(school,MANAGE_ROLE,"Sports manager",MANAGE,MANAGER,WRITE_ONLY,WAITING);
            role(school,MODULE_ROLE,"Module administrator","schools.modules.manage",MODULE_ADMIN);
            role(school,NEARBY_ROLE,"Other school function","students.read",NEARBY);
        }
        for (var school : List.of(A,B,PAGE)) toggle(school,true,0).andExpect(status().isOk());
        for (int i=1;i<=26;i++)
            execute(PAGE,"insert into school_sports_team(school_id,id,code,label) values ('%s','%s','PAGE%02d','Page team %d')"
                .formatted(PAGE,id(200+i),i,i));
    }

    @Test void defaultOffAndIndependentPermissionsNeverBecomePublishedOrAutomaticDataAccess()throws Exception {
        mvc.perform(get(root(OFF))).andExpect(status().isUnauthorized());
        req(get(root(OFF)),READER).andExpect(status().isForbidden());
        postTeam(OFF,MANAGER,"DEFAULT-OFF","Denied team").andExpect(status().isForbidden());
        assertThat(configuredRevision(OFF)).isZero();
        assertThat(count(OFF,"school_sports_team")).isZero();
        try {
            toggle(OFF,true,0).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
            req(get(root(OFF)),READER).andExpect(status().isOk()).andExpect(content().json("[]",true));
            for (var actor : List.of(MODULE_ADMIN,WRITE_ONLY,NEARBY))
                req(get(root(OFF)),actor).andExpect(status().isForbidden());
            for (var actor : List.of(MODULE_ADMIN,WRITE_ONLY,NEARBY,READER))
                postTeam(OFF,actor,"DENIED","Denied team").andExpect(status().isForbidden());
            mvc.perform(get("/api/v1/public/schools/sports-fixture-03"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.teams").doesNotExist());
            postTeam(OFF,MANAGER,"KEEP","Retained team").andExpect(status().isCreated());
            toggle(OFF,false,1).andExpect(status().isOk());
            req(get(root(OFF)),READER).andExpect(status().isForbidden());
            postTeam(OFF,MANAGER,"OFF","Denied after toggle").andExpect(status().isForbidden());
            assertThat(count(OFF,"school_sports_team")).isEqualTo(1);
            assertThat(audits(OFF)).isEqualTo(1);
            toggle(OFF,true,2).andExpect(status().isOk());
            req(get(root(OFF)),READER).andExpect(status().isOk()).andExpect(jsonPath("$[0].code").value("KEEP"));
        } finally {
            var revision=configuredRevision(OFF);
            if (revision==1||revision==3) toggle(OFF,false,revision).andExpect(status().isOk());
        }
    }

    @Test void exactTenantAndNativePermissionsExhaustTheStableBoundedPage()throws Exception {
        var rows=body(req(get(root(PAGE)),READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(header().doesNotExist("Content-Range")));
        assertThat(rows.size()).isEqualTo(25);
        for (int i=0;i<25;i++) {
            assertThat(rows.get(i).size()).isEqualTo(4);
            assertThat(rows.get(i).path("id").asText()).isEqualTo(id(201+i).toString());
            assertThat(rows.get(i).path("revision").asLong()).isZero();
        }
        req(get(root(PAGE)).param("limit","1").param("after",id(225).toString()),READER)
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(id(226).toString()));
        req(get(root(PAGE)).param("after",id(226).toString()),READER)
            .andExpect(status().isOk()).andExpect(content().json("[]",true));
        req(get(root(B)),READER).andExpect(status().isOk()).andExpect(jsonPath("$[?(@.code=='PAGE01')]").isEmpty());
        req(get(root(id(999))),READER).andExpect(status().isForbidden());
        assertThat(rawRows(null,id(201))).isZero();
        assertThat(rawRows(B,id(201))).isZero();
        assertThat(rawRows(PAGE,id(201))).isEqualTo(1);
    }

    @Test void strictCreateIsPrivateTenantLocalAndEmitsOneAuditForEachAcceptedRow()throws Exception {
        var a=body(postTeam(A,MANAGER," cedar_01 "," Cafe\u0301 Town ").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        var b=body(postTeam(B,MANAGER,"CEDAR_01","Other school team").andExpect(status().isCreated()));
        assertThat(a.size()).isEqualTo(2);
        assertThat(a.path("revision").asLong()).isZero();
        assertThat(UUID.fromString(a.path("id").asText())).isNotEqualTo(UUID.fromString(b.path("id").asText()));
        postTeam(A,MANAGER,"cedar_01","Duplicate").andExpect(status().isConflict());
        assertThat(body(req(get(root(A)),READER).andExpect(status().isOk())).toString()).contains("Café Town")
            .doesNotContain("Other school team","schoolId","actorSubject");
        assertThat(body(req(get(root(B)),READER).andExpect(status().isOk())).toString()).contains("Other school team")
            .doesNotContain("Café Town");
        assertThat(countExactAudit(A,UUID.fromString(a.path("id").asText()))).isEqualTo(1);
        assertThat(countExactAudit(B,UUID.fromString(b.path("id").asText()))).isEqualTo(1);
    }

    @Test void malformedRequestsAreRejectedWithoutCoercionOrWrites()throws Exception {
        for (var body : List.of("{\"code\":\"A\",\"code\":\"A\",\"label\":\"Team\"}",
                "{\"code\":\"B\",\"label\":\"Team\",\"label\":\"Team\"}", "{\"code\":\"C\",\"label\":12}",
                "{\"code\":\"D\",\"label\":\"<b>Team</b>\"}", "{\"code\":\"E\",\"label\":\"Team\",\"studentId\":\"other\"}",
                "{\"code\":\"F\",\"label\":\"Team\"}{}", "{\"code\":\"G\"}", "{\"code\":null,\"label\":\"Team\"}"))
            req(post(root(PAGE)),MANAGER,body).andExpect(status().isBadRequest());
        for (var limit : List.of("","0","26","01","1.0"))
            req(get(root(PAGE)).param("limit",limit),READER).andExpect(status().isBadRequest());
        req(get(root(PAGE)).param("limit","1","1"),READER).andExpect(status().isBadRequest());
        req(get(root(PAGE)).param("after",id(201).toString(),id(202).toString()),READER).andExpect(status().isBadRequest());
        req(get(root(PAGE)).param("after","1-1-1-1-1"),READER).andExpect(status().isBadRequest());
        req(get(root(PAGE)).param("child",id(201).toString()),READER).andExpect(status().isBadRequest());
        assertThat(count(PAGE,"school_sports_team")).isEqualTo(26);
        assertThat(audits(PAGE)).isZero();
    }

    @Test void duplicateConcurrentCreatesProduceOneReceiptAndOneAudit()throws Exception {
        try (var pool=Executors.newFixedThreadPool(2)) {
            var start=new CountDownLatch(1);
            var one=pool.submit(()-> { if(!start.await(5,TimeUnit.SECONDS))throw new AssertionError("Fixture start");
                return postTeam(A,MANAGER,"race-team","Racing team").andReturn().getResponse().getStatus(); });
            var two=pool.submit(()-> { if(!start.await(5,TimeUnit.SECONDS))throw new AssertionError("Fixture start");
                return postTeam(A,MANAGER,"RACE-TEAM","Another racing team").andReturn().getResponse().getStatus(); });
            start.countDown();
            assertThat(List.of(one.get(10,TimeUnit.SECONDS),two.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        var teams=body(req(get(root(A)),READER).andExpect(status().isOk()));
        var ids=new java.util.ArrayList<UUID>();
        for (var row : teams) if (row.path("code").asText().equals("RACE-TEAM"))
            ids.add(UUID.fromString(row.path("id").asText()));
        assertThat(ids).hasSize(1);
        assertThat(countExactAudit(A,ids.getFirst())).isEqualTo(1);
    }

    @Test void revokedGrantWhileWaitingOnModuleLockCannotCreateARecordOrAudit()throws Exception {
        try (var pool=Executors.newSingleThreadExecutor(); var blocker=fixture()) {
            blocker.setAutoCommit(false);
            int pid;
            try(var stmt=blocker.createStatement();var rows=stmt.executeQuery("select pg_backend_pid()")) {
                if(!rows.next())throw new AssertionError("Fixture PID");
                pid=rows.getInt(1);
            }
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")) {
                lock.setString(1,"eduverse:school-module:"+B+":sports");
                lock.execute();
            }
            var pending=pool.submit(()->postTeam(B,WAITING,"WAIT-REVOKED","Must not be recorded").andReturn().getResponse().getStatus());
            try {
                awaitModuleWait(pid);
                execute(B,"delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(B,WAITING,MANAGE_ROLE));
            } finally { blocker.rollback(); }
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
            req(get(root(B)),WAITING).andExpect(status().isOk())
                .andExpect(jsonPath("$[?(@.code=='WAIT-REVOKED')]").isEmpty());
            try(var c=fixture()) {
                c.setAutoCommit(false);scope(c,B);
                try(var p=c.prepareStatement("select count(*) from audit_event where school_id=? and actor_subject=? and action='sports.team.created'")){
                    p.setObject(1,B);p.setString(2,WAITING);
                    try(var r=p.executeQuery()){r.next();assertThat(r.getLong(1)).isZero();}
                }
            }
        }
    }

    private static UUID id(int v) { return UUID.fromString("d124c05a-a2c0-44cf-a200-%012d".formatted(v)); }
    private static String root(UUID school) { return "/api/v1/schools/"+school+"/sports/teams"; }
    private static String modules(UUID school) { return "/api/v1/schools/"+school+"/modules"; }
    private ResultActions toggle(UUID school,boolean enabled,long revision)throws Exception {
        return req(put(modules(school)+"/sports"),MODULE_ADMIN,
            "{\"enabled\":"+enabled+",\"expectedRevision\":"+revision+"}");
    }
    private long configuredRevision(UUID school)throws Exception{
        for(var entry:body(req(get(modules(school)),MODULE_ADMIN).andExpect(status().isOk())))
            if(entry.path("key").asText().equals("sports"))return entry.path("revision").asLong();
        throw new AssertionError("Sports catalog row missing");
    }
    private ResultActions postTeam(UUID school,String actor,String code,String label)throws Exception {
        return req(post(root(school)),actor,json.writeValueAsString(java.util.Map.of("code",code,"label",label)));
    }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor)throws Exception { return req(request,actor,null); }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception {
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(token->token.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception {
        return json.readTree(result.andReturn().getResponse().getContentAsByteArray());
    }
    private static void role(UUID school,UUID role,String label,String grant,String... actors)throws Exception {
        execute(school,"insert into school_role(school_id,id,label) values ('%s','%s','%s'); insert into role_permission values ('%s','%s','%s')"
            .formatted(school,role,label,school,role,grant));
        for(var actor:actors)execute(school,"insert into membership_role values ('%s','%s','%s')".formatted(school,actor,role));
    }
    private static long audits(UUID school)throws Exception {
        return count(school,"audit_event");
    }
    private static long count(UUID school,String table)throws Exception {
        String sql=switch(table) {
            case "school_sports_team" -> "select count(*) from school_sports_team where school_id=?";
            case "audit_event" -> "select count(*) from audit_event where school_id=? and action='sports.team.created'";
            default -> throw new AssertionError("Unexpected test table");
        };
        try(var c=fixture()) {
            c.setAutoCommit(false);scope(c,school);
            try(var p=c.prepareStatement(sql)){
                p.setObject(1,school);
                try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
            }
        }
    }
    private static long countExactAudit(UUID school,UUID id)throws Exception {
        try(var c=fixture()) {
            c.setAutoCommit(false);scope(c,school);
            try(var p=c.prepareStatement("select count(*) from audit_event where school_id=? and resource_id=? and action='sports.team.created'")){
                p.setObject(1,school);p.setObject(2,id);
                try(var r=p.executeQuery()){r.next();return r.getLong(1);}
            }
        }
    }
    private static long rawRows(UUID school,UUID id)throws Exception {
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"))) {
            c.setAutoCommit(false);
            if(school!=null)scope(c,school);
            try(var p=c.prepareStatement("select count(*) from school_sports_team where id=?")) {
                p.setObject(1,id);
                try(var r=p.executeQuery()){r.next();return r.getLong(1);}
            }
        }
    }
    private static void awaitModuleWait(int pid)throws Exception {
        long until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=fixture();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity where datname=current_database() and wait_event_type='Lock'
                and query ilike '%pg_advisory_xact_lock_shared%' and ?=any(pg_blocking_pids(pid)))
            """)){
            p.setInt(1,pid);
            while(System.nanoTime()<until) {
                try(var r=p.executeQuery()){if(r.next()&&r.getBoolean(1))return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected exact sports request blocked by module lock");
    }
    private static void execute(UUID school,String sql)throws Exception {
        try(var c=fixture();var s=c.createStatement()) {
            c.setAutoCommit(false);scope(c,school);s.execute(sql);c.commit();
        }
    }
    private static void scope(Connection c,UUID school)throws Exception {
        try(var p=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
            p.setString(1,school.toString());p.execute();
        }
    }
    private static Connection fixture()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
