package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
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
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedTransportSupervisorIssueTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedTransportSupervisorIssueTest {
    private static final UUID A=id(1),B=id(2),MANAGER_ROLE=id(3),TARGET_ROLE=id(4),
        STABLE=id(10),ARCHIVE=id(11),CONCURRENT=id(12),TARGET_WAIT=id(13),ISSUER_WAIT=id(14),LEGACY=id(15),DRAFT=id(16);
    private static final String MANAGER="reviewed-transport-issuer",OTHER="reviewed-transport-other-manager",
        TARGET="reviewed-transport-target",SECOND="reviewed-transport-second-target";
    private static final String MANAGE="transport.supervisors.manage",ASSIGNED="transport.routes.assigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:new UUID[]{A,B}){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic reviewed issue school','#123456','UTC','en-IN',false)",
                    school,"reviewed-transport-"+school.toString().substring(34));
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'transport',true,1)",school);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic target')",
                    school,MANAGER_ROLE,school,TARGET_ROLE);
                execute(db,"insert into role_permission values (?,?,?),(?,?,'transport.routes.manage'),(?,?,?)",
                    school,MANAGER_ROLE,MANAGE,school,MANAGER_ROLE,school,TARGET_ROLE,ASSIGNED);
                for(String subject:List.of(MANAGER,OTHER,TARGET,SECOND)){
                    execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,subject);
                    execute(db,"insert into membership_role values (?,?,?)",school,subject,
                        subject.equals(MANAGER)||subject.equals(OTHER)?MANAGER_ROLE:TARGET_ROLE);
                }
                for(UUID route:List.of(STABLE,ARCHIVE,CONCURRENT,TARGET_WAIT,ISSUER_WAIT,LEGACY,DRAFT))
                    execute(db,"insert into transport_route(school_id,id,code,label,state,revision) values (?,?,?,'Synthetic route',?,3)",
                        school,route,"R-"+route.toString().substring(34),route.equals(DRAFT)?"DRAFT":"PUBLISHED");
            }
            db.commit();
        }
    }

    @Test void exactOperationReplayAndReceiptAfterLegacyRevokeNeverRegrant()throws Exception{
        UUID operation=id(20);
        var created=read(issue(A,STABLE,MANAGER,operation,TARGET,3).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(created.size()).isEqualTo(5);
        assertThat(created.path("operationId").asText()).isEqualTo(operation.toString());
        assertThat(created.path("subject").asText()).isEqualTo(TARGET);
        assertThat(created.path("expectedRouteRevision").asLong()).isEqualTo(3);
        assertThat(created.path("revoked").isBoolean()).isTrue();
        assertThat(created.path("revoked").asBoolean()).isFalse();
        UUID grant=UUID.fromString(created.path("grantId").asText());
        assertThat(read(issue(A,STABLE,MANAGER,operation,TARGET,3).andExpect(status().isOk()))).isEqualTo(created);
        assertThat(read(receipt(A,STABLE,MANAGER,operation).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(created);
        issue(A,STABLE,MANAGER,id(21),TARGET,3).andExpect(status().isConflict());
        receipt(A,STABLE,MANAGER,id(21)).andExpect(status().isNotFound());
        issue(A,STABLE,MANAGER,operation,SECOND,3).andExpect(status().isConflict());
        issue(A,STABLE,MANAGER,operation,TARGET,2).andExpect(status().isConflict());
        issue(A,STABLE,OTHER,operation,TARGET,3).andExpect(status().isConflict());
        issue(A,ARCHIVE,MANAGER,operation,TARGET,3).andExpect(status().isConflict());
        receipt(A,STABLE,OTHER,operation).andExpect(status().isNotFound());
        receipt(A,ARCHIVE,MANAGER,operation).andExpect(status().isNotFound());
        receipt(B,STABLE,MANAGER,operation).andExpect(status().isNotFound());
        assertCounts(A,STABLE,1,1,1,0);
        assertCounts(B,STABLE,0,0,0,0);
        var peer=read(issue(B,STABLE,MANAGER,operation,TARGET,3).andExpect(status().isCreated()));
        assertThat(peer.path("grantId").asText()).isNotEqualTo(grant.toString());
        assertCounts(B,STABLE,1,1,1,0);
        try(var app=runtime()){
            app.setAutoCommit(false);
            try(var p=app.prepareStatement("select grant_id from transport_supervisor_issue_operation where operation_id=?")){
                p.setObject(1,operation);
                try(var rows=p.executeQuery()){assertThat(rows.next()).isFalse();}
                scope(app,A);
                try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getObject(1,UUID.class)).isEqualTo(grant);assertThat(rows.next()).isFalse();}
                scope(app,B);
                try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getObject(1,UUID.class).toString()).isEqualTo(peer.path("grantId").asText());assertThat(rows.next()).isFalse();}
            }finally{app.rollback();}
        }

        legacy(put(legacyPath(A,STABLE)+"/"+grant+"/revoke"),MANAGER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.active").value(false));
        var historic=read(issue(A,STABLE,MANAGER,operation,TARGET,3).andExpect(status().isOk()));
        assertThat(historic.path("grantId").asText()).isEqualTo(grant.toString());
        assertThat(historic.path("revoked").asBoolean()).isTrue();
        assertThat(read(receipt(A,STABLE,MANAGER,operation).andExpect(status().isOk()))).isEqualTo(historic);
        assertCounts(A,STABLE,1,1,1,1);

        // Runtime role cannot restore a terminal reviewed grant or rewrite
        ///delete its evidence. Another exact new review can grant afresh.
        try(var app=runtime()){
            app.setAutoCommit(false);
            scope(app,A);
            reject(app,"23514",()->execute(app,"update transport_supervisor_grant set revoked_at=null where school_id=? and route_id=? and id=?",A,STABLE,grant));
            reject(app,"42501",()->execute(app,"update transport_supervisor_issue_operation set expected_route_revision=2 where school_id=? and operation_id=?",A,operation));
            reject(app,"42501",()->execute(app,"delete from transport_supervisor_issue_operation where school_id=? and operation_id=?",A,operation));
            app.rollback();
        }
        var fresh=read(issue(A,STABLE,MANAGER,id(22),TARGET,3).andExpect(status().isCreated()));
        assertThat(fresh.path("grantId").asText()).isNotEqualTo(grant.toString());
        assertCounts(A,STABLE,2,2,2,1);
        assertThat(read(receipt(A,STABLE,MANAGER,operation).andExpect(status().isOk()))).isEqualTo(historic);
        assertCounts(B,STABLE,1,1,1,0);
    }

    @Test void historicalReceiptSurvivesTargetAuthorityLossAndArchiveButNewIssuanceDoesNot()throws Exception{
        UUID operation=id(30);
        var created=read(issue(A,ARCHIVE,MANAGER,operation,TARGET,3).andExpect(status().isCreated()));
        // The ordinary archive route does not revoke a supervisor row.
        legacy(put(route(A,ARCHIVE)+"/publication"),MANAGER,"{\"state\":\"ARCHIVED\",\"expectedRevision\":3}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("ARCHIVED"));
        changePermission(A,TARGET_ROLE,ASSIGNED,false);
        try{
            assertThat(read(issue(A,ARCHIVE,MANAGER,operation,TARGET,3).andExpect(status().isOk()))).isEqualTo(created);
            assertThat(read(receipt(A,ARCHIVE,MANAGER,operation).andExpect(status().isOk()))).isEqualTo(created);
            issue(A,ARCHIVE,MANAGER,id(31),TARGET,4).andExpect(status().isConflict());
            issue(A,DRAFT,MANAGER,id(32),TARGET,3).andExpect(status().isConflict());
        }finally{changePermission(A,TARGET_ROLE,ASSIGNED,true);}
        changePermission(A,MANAGER_ROLE,MANAGE,false);
        try{
            receipt(A,ARCHIVE,MANAGER,operation).andExpect(status().isForbidden());
            issue(A,ARCHIVE,MANAGER,operation,TARGET,3).andExpect(status().isForbidden());
        }finally{changePermission(A,MANAGER_ROLE,MANAGE,true);}
        assertCounts(A,ARCHIVE,1,1,1,0);
        assertCounts(A,DRAFT,0,0,0,0);
    }

    @Test void simultaneousSameOperationHasOneGrantOneAuditAndOneDurableReceipt()throws Exception{
        UUID operation=id(40);
        try(var pool=Executors.newFixedThreadPool(2);var blocker=owner()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:transport-supervisor-issue:"+A+":"+operation);
            var first=pool.submit(()->issue(A,CONCURRENT,MANAGER,operation,TARGET,3).andReturn().getResponse());
            var second=pool.submit(()->issue(A,CONCURRENT,MANAGER,operation,TARGET,3).andReturn().getResponse());
            try{
                awaitBlocked(blocker,"transport_issue_operation_lock",2);
                blocker.rollback();
                var a=first.get(15,TimeUnit.SECONDS);var b=second.get(15,TimeUnit.SECONDS);
                assertThat(List.of(a.getStatus(),b.getStatus())).containsExactlyInAnyOrder(201,200);
                assertThat(json.readTree(a.getContentAsString())).isEqualTo(json.readTree(b.getContentAsString()));
                assertCounts(A,CONCURRENT,1,1,1,0);
            }finally{blocker.rollback();}
        }
    }

    @Test void targetAndLateIssuerForeignKeyWaitsReproveBothAuthoritiesAndRollbackAllEvidence()throws Exception{
        blockedIssue(TARGET_WAIT,id(50),TARGET,TARGET_ROLE,ASSIGNED,"with effective as",404);
        blockedIssue(ISSUER_WAIT,id(51),MANAGER,MANAGER_ROLE,MANAGE,"insert into transport_supervisor_issue_operation",403);
    }

    @Test void newOperationRequiresExactCanonicalInputAndLegacyBehaviorRemainsUnlinked()throws Exception{
        UUID operation=id(60);
        String path=issues(A,LEGACY);
        mvc.perform(post(path)).andExpect(status().isUnauthorized());
        issue(A,LEGACY,TARGET,operation,SECOND,3).andExpect(status().isForbidden());
        issue(A,LEGACY,MANAGER,operation,MANAGER,3).andExpect(status().isForbidden());
        issue(A,LEGACY,MANAGER,operation,TARGET,2).andExpect(status().isConflict());
        String valid=input(operation,TARGET,3);
        for(String body:List.of(valid.replace("\"expectedRouteRevision\":3","\"expectedRouteRevision\":\"3\""),
            valid.replace("\"expectedRouteRevision\":3","\"expectedRouteRevision\":3.0"),
            valid.replace("\"expectedRouteRevision\":3","\"expectedRouteRevision\":-1"),
            valid.replace("\"expectedRouteRevision\":3","\"expectedRouteRevision\":3,\"expectedRouteRevision\":3"),
            valid.replace("\"expectedRouteRevision\":3","\"expectedRouteRevision\":3,\"other\":true"),
            valid+" {}",valid.replace(operation.toString(),operation.toString().toUpperCase()),
            valid.replace(operation.toString(),"00000000-0000-0000-0000-000000000000"),
            valid.replace(TARGET,TARGET+"\\ud800"))){
            legacy(post(path),MANAGER,body).andExpect(status().isBadRequest());
        }
        legacy(post(path).param("unknown","true"),MANAGER,valid).andExpect(status().isBadRequest());
        receipt(A,LEGACY,MANAGER,operation).andExpect(status().isNotFound());
        assertCounts(A,LEGACY,0,0,0,0);

        var plain=read(legacy(post(legacyPath(A,LEGACY)),MANAGER,"{\"subject\":\""+TARGET+"\"}")
            .andExpect(status().isCreated()));
        UUID grant=UUID.fromString(plain.path("id").asText());
        legacy(post(legacyPath(A,LEGACY)),MANAGER,"{\"subject\":\""+TARGET+"\"}").andExpect(status().isConflict());
        legacy(put(legacyPath(A,LEGACY)+"/"+grant+"/revoke"),MANAGER,null).andExpect(status().isOk());
        try(var app=runtime()){
            app.setAutoCommit(false);scope(app,A);
            // The new conditional guard does not affect unlinked V51 rows.
            execute(app,"update transport_supervisor_grant set revoked_at=null where school_id=? and route_id=? and id=?",A,LEGACY,grant);
            app.rollback(); // fixture-only observation
        }
        assertCounts(A,LEGACY,1,0,1,1);
    }

    private void blockedIssue(UUID route,UUID operation,String member,UUID role,String permission,String queryPart,int status)throws Exception{
        try(var worker=Executors.newSingleThreadExecutor();var blocker=owner()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select subject from school_membership where school_id=? and subject=? for update")){
                lock.setObject(1,A);lock.setString(2,member);
                try(var rows=lock.executeQuery()){assertThat(rows.next()).isTrue();}
            }
            var pending=worker.submit(()->issue(A,route,MANAGER,operation,TARGET,3).andReturn().getResponse());
            boolean removed=false;
            try{
                awaitBlocked(blocker,queryPart,1);
                changePermission(A,role,permission,false);removed=true;
                blocker.rollback();
                var rejected=pending.get(15,TimeUnit.SECONDS);
                assertThat(rejected.getStatus()).isEqualTo(status);
                assertThat(rejected.getContentAsString()).doesNotContain(TARGET);
                assertCounts(A,route,0,0,0,0);
            }finally{
                blocker.rollback();
                if(removed)changePermission(A,role,permission,true);
            }
        }
        receipt(A,route,MANAGER,operation).andExpect(status().isNotFound());
        issue(A,route,MANAGER,operation,TARGET,3).andExpect(status().isCreated());
        assertCounts(A,route,1,1,1,0);
        assertCounts(B,route,0,0,0,0);
    }

    private ResultActions issue(UUID school,UUID route,String actor,UUID operation,String target,long revision)throws Exception{
        return legacy(post(issues(school,route)),actor,input(operation,target,revision));
    }
    private ResultActions receipt(UUID school,UUID route,String actor,UUID operation)throws Exception{
        return legacy(get(issues(school,route)+"/"+operation),actor,null);
    }
    private ResultActions legacy(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode read(ResultActions response)throws Exception{return json.readTree(response.andReturn().getResponse().getContentAsString());}
    private static String input(UUID operation,String subject,long revision){
        return "{\"operationId\":\""+operation+"\",\"subject\":\""+subject+"\",\"expectedRouteRevision\":"+revision+"}";
    }
    private static String route(UUID school,UUID route){return "/api/v1/schools/"+school+"/transport/routes/"+route;}
    private static String issues(UUID school,UUID route){return route(school,route)+"/supervisor-issues";}
    private static String legacyPath(UUID school,UUID route){return route(school,route)+"/supervisors";}
    private static UUID id(int n){return UUID.fromString("a128e001-8f27-4018-8000-%012d".formatted(n));}
    private static Connection owner()throws Exception{return connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD");}
    private static Connection runtime()throws Exception{return connect("EDU_DB_USER","EDU_DB_PASSWORD");}
    private static Connection connect(String user,String password)throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv(user),System.getenv(password));
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static void scope(Connection db,UUID school)throws Exception{
        execute(db,"select set_config('eduverse.school_id',?,true)",school.toString());
    }
    private static void changePermission(UUID school,UUID role,String permission,boolean restore)throws Exception{
        try(var db=owner();var p=db.prepareStatement(restore?"insert into role_permission values (?,?,?)":
            "delete from role_permission where school_id=? and role_id=? and permission=?")){
            p.setObject(1,school);p.setObject(2,role);p.setString(3,permission);assertThat(p.executeUpdate()).isEqualTo(1);
        }
    }
    private static void awaitBlocked(Connection blocker,String queryPart,int expected)throws Exception{
        try(var own=blocker.createStatement();var pid=own.executeQuery("select pg_backend_pid()");var db=owner();
            var p=db.prepareStatement("select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and lower(query) like ?")){
            pid.next();p.setInt(1,pid.getInt(1));p.setString(2,"%"+queryPart+"%");
            long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            do{try(var rows=p.executeQuery()){rows.next();if(rows.getInt(1)>=expected)return;}Thread.sleep(25);}
            while(System.nanoTime()<deadline);
        }
        throw new AssertionError("Expected exact reviewed supervisor operation wait was not observed");
    }
    private static void assertCounts(UUID school,UUID route,long grants,long operations,long issues,long revoked)throws Exception{
        try(var db=owner();var p=db.prepareStatement("""
            select (select count(*) from transport_supervisor_grant where school_id=? and route_id=?),
                (select count(*) from transport_supervisor_issue_operation where school_id=? and route_id=?),
                (select count(*) from audit_event where school_id=? and target_resource_id=? and action='transport.supervisor.granted'),
                (select count(*) from audit_event where school_id=? and target_resource_id=? and action='transport.supervisor.revoked')
            """)){
            for(int i=1;i<=7;i+=2){p.setObject(i,school);p.setObject(i+1,route);}
            try(var rows=p.executeQuery()){
                rows.next();assertThat(rows.getLong(1)).isEqualTo(grants);assertThat(rows.getLong(2)).isEqualTo(operations);
                assertThat(rows.getLong(3)).isEqualTo(issues);assertThat(rows.getLong(4)).isEqualTo(revoked);
            }
        }
    }
    @FunctionalInterface private interface SqlOperation{void run()throws Exception;}
    private static void reject(Connection db,String state,SqlOperation operation)throws Exception{
        var point=db.setSavepoint();
        try{assertThat(assertThrows(SQLException.class,operation::run).getSQLState()).isEqualTo(state);}
        finally{db.rollback(point);db.releaseSavepoint(point);}
    }
}
