package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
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
@Import(TransportSupervisorGrantRaceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class TransportSupervisorGrantRaceTest {
    private static final UUID A=id(1),B=id(2),MANAGER_ROLE=id(3),TARGET_ROLE=id(4);
    private static final UUID ACTOR_WAIT=id(10),TARGET_WAIT=id(11),STABLE=id(12);
    private static final String MANAGER="transport-issue-fixture-manager",TARGET="transport-issue-fixture-target",
        FOREIGN="transport-issue-fixture-foreign";
    private static final String MANAGE="transport.supervisors.manage",ASSIGNED="transport.routes.assigned";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder fixtureOnly(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @BeforeAll void seed()throws Exception{
        for(var school:new UUID[]{A,B}){
            String target=school.equals(A)?TARGET:FOREIGN;
            try(var c=fixture();var s=c.createStatement()){
                c.setAutoCommit(false);
                s.execute("select set_config('eduverse.school_id','"+school+"',true)");
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%1$s','transport-issue-fixture-%2$s','Synthetic issue school','#164E63','UTC','en-IN',false);
                    insert into school_module_setting(school_id,module_key,enabled,revision) values ('%1$s','transport',true,1);
                    insert into school_membership(school_id,subject) values ('%1$s','%3$s'),('%1$s','%4$s');
                    insert into school_role(school_id,id,label) values ('%1$s','%5$s','Synthetic manager'),('%1$s','%6$s','Synthetic target');
                    insert into role_permission values ('%1$s','%5$s','%7$s'),('%1$s','%6$s','%8$s');
                    insert into membership_role values ('%1$s','%3$s','%5$s'),('%1$s','%4$s','%6$s');
                    insert into transport_route(school_id,id,code,label,state) values
                    ('%1$s','%9$s','R-10','Synthetic actor wait route','PUBLISHED'),
                    ('%1$s','%10$s','R-11','Synthetic target wait route','PUBLISHED'),
                    ('%1$s','%11$s','R-12','Synthetic stable route','PUBLISHED')
                    """.formatted(school,school.toString().substring(34),MANAGER,target,MANAGER_ROLE,TARGET_ROLE,
                        MANAGE,ASSIGNED,ACTOR_WAIT,TARGET_WAIT,STABLE));
                c.commit();
            }
        }
    }

    @Test void managerPermissionLostDuringMembershipFkWaitRollsBackGrantAndAudit()throws Exception{
        blockedIssue(ACTOR_WAIT,MANAGER_ROLE,MANAGE,403);
    }

    @Test void targetPermissionLostDuringMembershipFkWaitRollsBackGrantAndAudit()throws Exception{
        blockedIssue(TARGET_WAIT,TARGET_ROLE,ASSIGNED,404);
    }

    @Test void currentSameSchoolAuthorityCreatesOneExactGrantAndKeepsForeignScopeSeparate()throws Exception{
        request(post(grants(A,STABLE)),MANAGER,FOREIGN).andExpect(status().isNotFound());
        request(post(grants(B,STABLE)),MANAGER,TARGET).andExpect(status().isNotFound());
        request(post(grants(A,STABLE)),MANAGER,MANAGER).andExpect(status().isForbidden());
        request(post(grants(A,STABLE)),TARGET,MANAGER).andExpect(status().isForbidden());
        request(post(grants(A,STABLE)),MANAGER,TARGET).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.subject").value(TARGET)).andExpect(jsonPath("$.active").value(true));
        request(post(grants(A,STABLE)),MANAGER,TARGET).andExpect(status().isConflict());
        request(get(grants(A,STABLE)),MANAGER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].subject").value(TARGET));
        request(get(grants(B,STABLE)),MANAGER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        assertCounts(A,STABLE,1);
        assertCounts(B,STABLE,0);
    }

    private void blockedIssue(UUID route,UUID lostRole,String lostPermission,int expectedStatus)throws Exception{
        assertCounts(A,route,0);
        assertCounts(B,route,0);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()){
            blocker.setAutoCommit(false);
            int pid;
            try(var s=blocker.createStatement();var rows=s.executeQuery("select pg_backend_pid()")){
                assertThat(rows.next()).isTrue();pid=rows.getInt(1);
            }
            try(var s=blocker.createStatement()){
                s.execute("select set_config('eduverse.school_id','"+A+"',true)");
            }
            // Grant INSERT references this exact membership. Its FK key-share
            // must wait even after the API acquired the independent route lock.
            try(var lock=blocker.prepareStatement("select subject from school_membership where school_id=? and subject=? for update")){
                lock.setObject(1,A);lock.setString(2,TARGET);
                try(var rows=lock.executeQuery()){assertThat(rows.next()).isTrue();}
            }
            var pending=pool.submit(()->request(post(grants(A,route)),MANAGER,TARGET).andReturn().getResponse());
            boolean removed=false;
            try{
                awaitInsertWait(pid);
                changePermission(lostRole,lostPermission,false);removed=true;
                blocker.rollback();
                var denied=pending.get(10,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(expectedStatus);
                assertThat(denied.getContentAsString()).doesNotContain(TARGET);
                assertCounts(A,route,0);
                assertCounts(B,route,0);
            }finally{
                blocker.rollback();
                if(removed)changePermission(lostRole,lostPermission,true);
            }
        }
        // Regranted role permits an intentional fresh request, not a hidden grant
        // left by the denied request. Exactly one new grant and audit commit now.
        request(post(grants(A,route)),MANAGER,TARGET).andExpect(status().isCreated())
            .andExpect(jsonPath("$.subject").value(TARGET));
        assertCounts(A,route,1);
        assertCounts(B,route,0);
    }

    private static void changePermission(UUID role,String permission,boolean restore)throws Exception{
        try(var c=fixture()){
            c.setAutoCommit(false);
            try(var s=c.createStatement()){s.execute("select set_config('eduverse.school_id','"+A+"',true)");}
            var query=restore?"insert into role_permission(school_id,role_id,permission) values (?,?,?)":
                "delete from role_permission where school_id=? and role_id=? and permission=?";
            try(var p=c.prepareStatement(query)){
                p.setObject(1,A);p.setObject(2,role);p.setString(3,permission);
                assertThat(p.executeUpdate()).isEqualTo(1);
            }
            c.commit();
        }
    }

    private static void awaitInsertWait(int blockerPid)throws Exception{
        // pg_stat_activity may truncate the query after the long authority CTE.
        // Only the INSERT, not the plain proof SELECT, can wait on this FK row.
        long until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=fixture();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and wait_event_type='Lock'
                  and (query ilike '%insert into transport_supervisor_grant%' or query ilike '%with effective as (%')
                  and ?=any(pg_blocking_pids(pid)))
            """)){
            p.setInt(1,blockerPid);
            while(System.nanoTime()<until){
                try(var rows=p.executeQuery()){if(rows.next()&&rows.getBoolean(1))return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected exact synthetic grant INSERT to wait on membership FK");
    }

    private static void assertCounts(UUID school,UUID route,long expected)throws Exception{
        try(var c=fixture()){
            c.setAutoCommit(false);
            try(var s=c.createStatement()){s.execute("select set_config('eduverse.school_id','"+school+"',true)");}
            try(var p=c.prepareStatement("""
                select (select count(*) from transport_supervisor_grant where school_id=? and route_id=?),
                    (select count(*) from audit_event where school_id=? and target_resource_id=? and action='transport.supervisor.granted')
                """)){
                p.setObject(1,school);p.setObject(2,route);p.setObject(3,school);p.setObject(4,route);
                try(var rows=p.executeQuery()){
                    assertThat(rows.next()).isTrue();
                    assertThat(rows.getLong(1)).isEqualTo(expected);
                    assertThat(rows.getLong(2)).isEqualTo(expected);
                }
            }
        }
    }

    private ResultActions request(MockHttpServletRequestBuilder request,String actor,String subject)throws Exception{
        if(subject!=null)request.contentType(MediaType.APPLICATION_JSON).content("{\"subject\":\""+subject+"\"}");
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String grants(UUID school,UUID route){
        return "/api/v1/schools/"+school+"/transport/routes/"+route+"/supervisors";
    }
    private static UUID id(int n){return UUID.fromString("d3f7ac91-f5b4-4c63-83ac-%012d".formatted(n));}
    private static Connection fixture()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
