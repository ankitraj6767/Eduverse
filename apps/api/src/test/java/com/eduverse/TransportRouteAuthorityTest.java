package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.concurrent.Callable;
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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TransportRouteAuthorityTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class TransportRouteAuthorityTest {
    private static final String SCHOOL="d109f904-50c0-4a51-9000-000000000001";
    private static final String OTHER="d109f904-50c0-4a51-9000-000000000002";
    private static final String PUBLISHED="d109f904-50c0-4a51-9000-000000000003";
    private static final String UNRELATED="d109f904-50c0-4a51-9000-000000000004";
    private static final String DRAFT="d109f904-50c0-4a51-9000-000000000005";
    private static final String STOP="d109f904-50c0-4a51-9000-000000000006";
    private static final String ASSIGNED_ROLE="d109f904-50c0-4a51-9000-000000000007";
    private static final String READ_ROLE="d109f904-50c0-4a51-9000-000000000008";
    private static final String MANAGE_ROLE="d109f904-50c0-4a51-9000-000000000009";
    private static final String SUPERVISOR="route-review-synthetic-supervisor";
    private static final String REVOKED="route-review-synthetic-revoked";
    private static final String DEACTIVATED="route-review-synthetic-deactivated";
    private static final String CHANGED="route-review-synthetic-branch-changed";
    private static final String MANAGER="route-review-synthetic-manager";
    private static final String READER="route-review-synthetic-reader";
    private static final String DUAL="route-review-synthetic-dual";
    private static final String STRICT_REVOKED="route-review-synthetic-strict-revoked";
    private static final String EXACT_REVOKED="route-review-synthetic-exact-revoked";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder testPrincipalOnly() {
            return token->{throw new JwtException("Only injected synthetic principals are accepted");};
        }
    }

    @BeforeAll void seed()throws Exception {
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
              values ('%1$s','synthetic-route-authority','Synthetic route school','#164E63','Asia/Kolkata','en-IN',false),
                     ('%2$s','synthetic-route-other','Synthetic other school','#164E63','UTC','en-IN',false);
            insert into school_module_setting(school_id,module_key,enabled,revision)
              values ('%1$s','transport',true,1),('%2$s','transport',true,1);
            insert into transport_route(school_id,id,code,label,state)
              values ('%1$s','%3$s','SCOPED','Assigned plan','PUBLISHED'),
                     ('%1$s','%4$s','OTHER','Unrelated plan','PUBLISHED'),
                     ('%1$s','%5$s','DRAFT','Private draft','DRAFT'),
                     ('%2$s','%3$s','FOREIGN','Foreign plan','PUBLISHED');
            insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off)
              values ('%1$s','%3$s','%6$s',1,'Synthetic stop','08:00','15:00');
            insert into school_role(school_id,id,label)
              values ('%1$s','%7$s','Synthetic assigned'),('%1$s','%8$s','Synthetic reader'),('%1$s','%9$s','Synthetic manage');
            insert into role_permission
              values ('%1$s','%7$s','transport.routes.assigned'),('%1$s','%8$s','transport.routes.read'),
                     ('%1$s','%9$s','transport.routes.manage');
            """.formatted(SCHOOL,OTHER,PUBLISHED,UNRELATED,DRAFT,STOP,ASSIGNED_ROLE,READ_ROLE,MANAGE_ROLE));
        for(var actor:new String[]{SUPERVISOR,REVOKED,DEACTIVATED,CHANGED,MANAGER,READER,DUAL,STRICT_REVOKED,EXACT_REVOKED}) {
            execute("insert into school_membership(school_id,subject) values ('%s','%s')".formatted(SCHOOL,actor));
            if(actor.equals(READER)) execute(addRole(actor,READ_ROLE));
            else if(actor.equals(MANAGER)) execute(addRole(actor,MANAGE_ROLE));
            else {
                execute(addRole(actor,ASSIGNED_ROLE));
                execute("""
                    insert into transport_supervisor_grant(school_id,route_id,subject,id)
                    values ('%s','%s','%s','%s')
                    """.formatted(SCHOOL,PUBLISHED,actor,java.util.UUID.randomUUID()));
            }
        }
        for(var dual:new String[]{CHANGED,DUAL,STRICT_REVOKED,EXACT_REVOKED}) execute(addRole(dual,MANAGE_ROLE));
    }

    @Test void existingExactProjectionAndBroadOrScopedAuthorityRemainDistinct()throws Exception {
        detail(SCHOOL,PUBLISHED,SUPERVISOR).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.route.label").value("Assigned plan"))
            .andExpect(jsonPath("$.stops.length()").value(1))
            .andExpect(jsonPath("$.stops[0].pickup").value("08:00"));
        detail(SCHOOL,UNRELATED,SUPERVISOR).andExpect(status().isNotFound());
        detail(SCHOOL,DRAFT,SUPERVISOR).andExpect(status().isNotFound());
        detail(OTHER,PUBLISHED,SUPERVISOR).andExpect(status().isForbidden());
        detail(SCHOOL,UNRELATED,READER).andExpect(status().isOk()).andExpect(jsonPath("$.route.id").value(UNRELATED));
        detail(SCHOOL,DRAFT,READER).andExpect(status().isNotFound());
        detail(SCHOOL,DRAFT,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.route.state").value("DRAFT"));
    }

    @Test void scopedPermissionRevokedDuringRouteLockWaitCannotSwitchToNewBroadRead()throws Exception {
        blockedDetail(PUBLISHED,REVOKED,()->{
            execute(removeRole(REVOKED,ASSIGNED_ROLE)+"; "+addRole(REVOKED,READ_ROLE));
            return null;
        });
        detail(SCHOOL,UNRELATED,REVOKED).andExpect(status().isOk());
    }

    @Test void scopedMembershipDeactivationDuringRouteLockWaitDeniesReturn()throws Exception {
        blockedDetail(PUBLISHED,DEACTIVATED,()->{
            execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(SCHOOL,DEACTIVATED));
            return null;
        });
        detail(SCHOOL,PUBLISHED,DEACTIVATED).andExpect(status().isForbidden());
    }

    @Test void manageBranchRevokedDuringWaitCannotFallBackToAssigned()throws Exception {
        blockedDetail(DRAFT,CHANGED,()->{
            execute(removeRole(CHANGED,MANAGE_ROLE));
            return null;
        });
        detail(SCHOOL,DRAFT,CHANGED).andExpect(status().isNotFound());
        detail(SCHOOL,PUBLISHED,CHANGED).andExpect(status().isOk());
    }

    @Test void strictModeDoesNotUseBroadAuthorityEvenWhenActorAlsoManagesRoutes()throws Exception {
        String base=transport(SCHOOL);
        request(get(base+"/route-capabilities").param("assignedOnly","true"),DUAL).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canRead").value(true))
            .andExpect(jsonPath("$.canManage").value(false)).andExpect(jsonPath("$.timezone").value("Asia/Kolkata"));
        request(get(base+"/route-capabilities").param("assignedOnly","false"),DUAL).andExpect(status().isOk())
            .andExpect(jsonPath("$.canManage").value(true));
        request(get(base+"/routes").param("assignedOnly","true").param("limit","1"),DUAL).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(PUBLISHED));
        request(get(base+"/routes").param("assignedOnly","true").param("after",PUBLISHED),DUAL).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        request(get(base+"/routes").param("assignedOnly","false"),DUAL).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(3));
        request(get(base+"/routes/"+PUBLISHED).param("assignedOnly","true"),DUAL).andExpect(status().isOk())
            .andExpect(jsonPath("$.route.id").value(PUBLISHED)).andExpect(jsonPath("$.stops[0].dropOff").value("15:00"));
        for(var ungranted:new String[]{UNRELATED,DRAFT}){
            request(get(base+"/routes/"+ungranted).param("assignedOnly","true"),DUAL).andExpect(status().isNotFound());
            detail(SCHOOL,ungranted,DUAL).andExpect(status().isOk());
        }
        request(get(transport(OTHER)+"/routes/"+PUBLISHED).param("assignedOnly","true"),DUAL)
            .andExpect(status().isForbidden());
        for(var path:new String[]{"/route-capabilities","/routes","/routes/"+PUBLISHED})
            request(get(base+path).param("assignedOnly","true"),MANAGER).andExpect(status().isForbidden());
    }

    @Test void strictFlagIsOneExactLowercaseBooleanOnly()throws Exception {
        for(var path:new String[]{"/route-capabilities","/routes","/routes/"+PUBLISHED}) {
            for(var invalid:new String[]{"","TRUE","False"," false","true ","1","on","true,false"})
                request(get(transport(SCHOOL)+path).param("assignedOnly",invalid),DUAL).andExpect(status().isBadRequest());
            request(get(transport(SCHOOL)+path).param("assignedOnly","true","false"),DUAL).andExpect(status().isBadRequest());
            request(get(transport(SCHOOL)+path).param("assignedOnly","true","true"),DUAL).andExpect(status().isBadRequest());
        }
    }

    @Test void strictDetailLosesAssignedAuthorityDuringWaitDespiteContinuousManageGrant()throws Exception {
        blockedDetail(PUBLISHED,STRICT_REVOKED,true,()->{
            execute(removeRole(STRICT_REVOKED,ASSIGNED_ROLE));
            return null;
        });
        String base=transport(SCHOOL);
        for(var path:new String[]{"/route-capabilities","/routes","/routes/"+PUBLISHED})
            request(get(base+path).param("assignedOnly","true"),STRICT_REVOKED).andExpect(status().isForbidden());
        detail(SCHOOL,DRAFT,STRICT_REVOKED).andExpect(status().isOk());
    }

    @Test void strictScopeRequiresCurrentExactRouteGrantIndependentlyOfRole()throws Exception {
        execute("update transport_supervisor_grant set revoked_at=clock_timestamp() where school_id='%s' and route_id='%s' and subject='%s'"
            .formatted(SCHOOL,PUBLISHED,EXACT_REVOKED));
        String base=transport(SCHOOL);
        request(get(base+"/route-capabilities").param("assignedOnly","true"),EXACT_REVOKED).andExpect(status().isForbidden());
        request(get(base+"/routes").param("assignedOnly","true"),EXACT_REVOKED).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        request(get(base+"/routes/"+PUBLISHED).param("assignedOnly","true"),EXACT_REVOKED).andExpect(status().isNotFound());
        detail(SCHOOL,PUBLISHED,EXACT_REVOKED).andExpect(status().isOk());
    }

    private void blockedDetail(String route,String actor,Callable<Void> change)throws Exception {
        blockedDetail(route,actor,false,change);
    }

    private void blockedDetail(String route,String actor,boolean strict,Callable<Void> change)throws Exception {
        try(var pool=Executors.newSingleThreadExecutor();var blocker=connection();
            var lock=blocker.prepareStatement("select id from transport_route where school_id=?::uuid and id=?::uuid for update")) {
            blocker.setAutoCommit(false);
            int pid;
            try(var s=blocker.createStatement();var r=s.executeQuery("select pg_backend_pid()")){
                assertThat(r.next()).isTrue();pid=r.getInt(1);
            }
            lock.setString(1,SCHOOL);lock.setString(2,route);
            try(var r=lock.executeQuery()){assertThat(r.next()).isTrue();}
            var detailRequest=get(transport(SCHOOL)+"/routes/"+route);
            if(strict) detailRequest.param("assignedOnly","true");
            var pending=pool.submit(()->request(detailRequest,actor).andReturn().getResponse());
            try {
                awaitRouteWait(pid);
                change.call();
            }finally{blocker.rollback();}
            var rejected=pending.get(10,TimeUnit.SECONDS);
            assertThat(rejected.getStatus()).isEqualTo(403);
            assertThat(rejected.getContentAsString()).doesNotContain("Synthetic stop","Private draft","Assigned plan");
        }
    }

    private static void awaitRouteWait(int blockerPid)throws Exception {
        var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=connection();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and wait_event_type='Lock'
                  and query ilike '%transport_route%' and query ilike '%for share%'
                  and ? = any(pg_blocking_pids(pid)))
            """)){
            p.setInt(1,blockerPid);
            while(System.nanoTime()<until) {
                try(var r=p.executeQuery()){if(r.next()&&r.getBoolean(1))return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected route detail waiting on the exact fixture lock");
    }

    private ResultActions detail(String school,String route,String actor)throws Exception {
        return request(get(transport(school)+"/routes/"+route),actor);
    }
    private ResultActions request(MockHttpServletRequestBuilder req,String actor)throws Exception {
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String transport(String school) {
        return "/api/v1/schools/"+school+"/transport";
    }
    private static String addRole(String actor,String role) {
        return "insert into membership_role values ('%s','%s','%s')".formatted(SCHOOL,actor,role);
    }
    private static String removeRole(String actor,String role) {
        return "delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'".formatted(SCHOOL,actor,role);
    }
    private static void execute(String sql)throws Exception {
        try(var c=connection();var s=c.createStatement()){s.execute(sql);}
    }
    private static Connection connection()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
