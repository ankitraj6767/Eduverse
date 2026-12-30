package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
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
import org.springframework.http.MediaType;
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
@Import(GuardianRelationshipCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class GuardianRelationshipCurrentAuthorityTest {
    private static final UUID LEARNER=id(1),SIBLING=id(2),EMPTY=id(3),MISSING=id(4);
    private static final String STAFF="synthetic-relationship-staff",PEER="synthetic-relationship-peer",
        READ_ONLY="synthetic-relationship-read",MANAGE_ONLY="synthetic-relationship-manage",
        A="synthetic-guardian-a",B="synthetic-guardian-b",INACTIVE="synthetic-guardian-c",
        REVOKED="synthetic-guardian-d",ABSENT="synthetic-guardian-e";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID readRole,UUID manageRole,String actor){
        String route(UUID learner){return "/api/v1/schools/"+school+"/students/"+learner+"/guardians";}
    }

    @Test void existingTwoGrantBoundedPageAndIdempotentExactRevocationRemainUnchanged()throws Exception{
        var f=fixture(STAFF);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        read(f,LEARNER,STAFF,"",1).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(header().doesNotExist("Content-Range"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].length()").value(2)).andExpect(jsonPath("$[0].subject").value(A))
            .andExpect(jsonPath("$[0].verifiedAt").isNotEmpty());
        read(f,LEARNER,STAFF,A,100).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].subject").value(B));
        read(f,LEARNER,STAFF,B,100).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        read(f,EMPTY,STAFF,"",100).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(header().doesNotExist("Content-Range"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andExpect(jsonPath("$.length()").value(0));
        read(f,MISSING,STAFF,"",100).andExpect(status().isNotFound());
        revoke(f,MISSING,STAFF,A).andExpect(status().isNotFound());
        for(String actor:List.of(READ_ONLY,MANAGE_ONLY,A)){
            read(f,LEARNER,actor,"",100).andExpect(status().isForbidden());
            read(f,MISSING,actor,"",100).andExpect(status().isForbidden());
            revoke(f,LEARNER,actor,A).andExpect(status().isForbidden());
        }
        read(peer,LEARNER,STAFF,"",100).andExpect(status().isForbidden());
        revoke(peer,LEARNER,STAFF,A).andExpect(status().isForbidden());
        revoke(f,LEARNER,STAFF,ABSENT).andExpect(status().isNoContent());
        revoke(f,LEARNER,STAFF,REVOKED).andExpect(status().isNoContent());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var otherBefore=protectedRows(f);
        revoke(f,LEARNER,STAFF,A).andExpect(status().isNoContent());
        read(f,LEARNER,STAFF,"",100).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].subject").value(B));
        try(var c=db()){
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=? and student_id=? and subject=? and revoked_at is not null",f.school(),LEARNER,A)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='school.guardian.revoked' and resource_id=? and target_subject=?",f.school(),STAFF,LEARNER,A)).isEqualTo(1);
        }
        var revoked=stored(f);
        revoke(f,LEARNER,STAFF,A).andExpect(status().isNoContent());
        assertThat(stored(f)).isEqualTo(revoked);assertThat(protectedRows(f)).isEqualTo(otherBefore);
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualTargetAndPageRelationWaitDenyBeforeAnyRowsOrAbsence()throws Exception{
        for(String phase:List.of("target","page"))
            for(UUID learner:phase.equals("target")?List.of(LEARNER,MISSING):List.of(LEARNER,EMPTY))
                for(String loss:List.of("read","manage","member")){
                    var f=fixture(STAFF);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
                    try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                        blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                        exec(blocker,phase.equals("target")?"lock table student in access exclusive mode":
                            "lock table guardian_relationship in access exclusive mode");
                        var pending=pool.submit(()->read(f,learner,STAFF,"",100).andReturn().getResponse());
                        try{
                            await(observer,pid,phase.equals("target")?"%count(distinct rp.permission)%":"%with authority as materialized%",pending);
                            lose(blocker,f,loss);blocker.commit();
                        }finally{blocker.rollback();}
                        var response=pending.get(30,TimeUnit.SECONDS);
                        forbidden(response.getStatus(),response.getContentAsString(),f.route(learner));
                    }
                    assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
                }
    }

    @Test void actualPageWaitReturnsFreshBoundedRelationshipProjection()throws Exception{
        var f=fixture(STAFF);var peer=fixture(PEER);var peerBefore=stored(peer);var otherBefore=protectedRows(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table guardian_relationship in access exclusive mode");
            var pending=pool.submit(()->read(f,LEARNER,STAFF,"",1).andReturn().getResponse());
            try{
                await(observer,pid,"%with authority as materialized%",pending);
                exec(blocker,"update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject=?",f.school(),LEARNER,A);
                blocker.commit();
            }finally{blocker.rollback();}
            var response=pending.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(200);
            var rows=json.readTree(response.getContentAsString());
            assertThat(rows.size()).isEqualTo(1);assertThat(rows.get(0).size()).isEqualTo(2);
            assertThat(rows.get(0).path("subject").asText()).isEqualTo(B);
        }
        try(var c=db()){assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();}
        assertThat(protectedRows(f)).isEqualTo(otherBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void coherentFinalEmptyPageStillRequiresBothGrantsAfterActualWait()throws Exception{
        for(boolean loseGrant:List.of(false,true)){
            var f=fixture(STAFF);var peer=fixture(PEER);var peerBefore=stored(peer);var protectedBefore=protectedRows(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table guardian_relationship in access exclusive mode");
                var pending=pool.submit(()->read(f,LEARNER,STAFF,"",1).andReturn().getResponse());
                try{
                    await(observer,pid,"%with authority as materialized%",pending);
                    exec(blocker,"update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject in (?,?)",f.school(),LEARNER,A,B);
                    if(loseGrant)lose(blocker,f,"manage");
                    blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                if(loseGrant)forbidden(response.getStatus(),response.getContentAsString(),f.route(LEARNER));
                else{
                    assertThat(response.getStatus()).isEqualTo(200);
                    assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
                    assertThat(response.getHeader("Content-Range")).isNull();
                    assertThat(response.getContentType()).isEqualTo(MediaType.APPLICATION_JSON_VALUE);
                    var rows=json.readTree(response.getContentAsString());
                    assertThat(rows.isArray()).isTrue();assertThat(rows.size()).isZero();
                }
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from guardian_relationship where school_id=? and student_id=? and subject in (?,?) and revoked_at is not null",f.school(),LEARNER,A,B)).isEqualTo(2);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            }
            assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualExactLockUpdateAndAuditWaitDenyAndRollbackIncludingNoOp()throws Exception{
        for(String phase:List.of("lock","update","audit"))
            for(String subject:phase.equals("audit")?List.of(A):List.of(A,ABSENT,REVOKED))
                for(String loss:List.of("read","manage","member")){
                    var f=fixture(STAFF);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
                    try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                        blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                        switch(phase){
                            case "lock"->exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:guardian:"+f.school()+":"+LEARNER+":"+subject);
                            case "update"->exec(blocker,"lock table guardian_relationship in access exclusive mode");
                            case "audit"->exec(blocker,"lock table audit_event in access exclusive mode");
                            default->throw new AssertionError(phase);
                        }
                        var pending=pool.submit(()->revoke(f,LEARNER,STAFF,subject).andReturn().getResponse());
                        try{
                            String marker=switch(phase){
                                case "lock"->"%pg_advisory_xact_lock%";
                                case "update"->"%update guardian_relationship set revoked_at%";
                                default->"%insert into audit_event%";
                            };
                            await(observer,pid,marker,pending);lose(blocker,f,loss);blocker.commit();
                        }finally{blocker.rollback();}
                        var response=pending.get(30,TimeUnit.SECONDS);
                        forbidden(response.getStatus(),response.getContentAsString(),f.route(LEARNER));
                    }
                    assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
                }
    }

    private void forbidden(int status,String body,String path)throws Exception{
        assertThat(status).isEqualTo(403);
        assertThat(json.readTree(body)).isEqualTo(json.createObjectNode()
            .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",path));
    }
    private ResultActions read(Fixture f,UUID learner,String actor,String after,int limit)throws Exception{
        return mvc.perform(get(f.route(learner)).param("after",after).param("limit",Integer.toString(limit))
            .with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions revoke(Fixture f,UUID learner,String actor,String subject)throws Exception{
        return mvc.perform(delete(f.route(learner)).with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(json.createObjectNode().put("subject",subject).toString()));
    }
    private static void lose(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "read"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='students.read'",f.school(),f.readRole());
            case "manage"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='students.guardians.manage'",f.school(),f.manageRole());
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic guardian school','#164E63','UTC','en-IN',false)",school,"synth-guardian-rel-"+school);
            for(String subject:List.of(actor,READ_ONLY,MANAGE_ONLY,A,B,INACTIVE,REVOKED,ABSENT))
                exec(c,"insert into school_membership(school_id,subject,active) values (?,?,?)",school,subject,!subject.equals(INACTIVE));
            UUID read=role(c,school,actor,"students.read"),manage=role(c,school,actor,"students.guardians.manage");
            role(c,school,READ_ONLY,"students.read");role(c,school,MANAGE_ONLY,"students.guardians.manage");
            for(UUID learner:List.of(LEARNER,SIBLING,EMPTY))
                exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?, 'Synthetic learner')",school,learner,"G-"+learner);
            for(String subject:List.of(A,B,INACTIVE,REVOKED))
                exec(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,LEARNER,subject);
            exec(c,"update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject=?",school,LEARNER,REVOKED);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject) values (?,?,?)",school,SIBLING,A);
            c.commit();return new Fixture(school,read,manage,actor);
        }
    }
    private static UUID role(Connection c,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic "+role);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        return digest(f,List.of("student","guardian_relationship","school_member_invite","audit_event"));
    }
    private static List<String> protectedRows(Fixture f)throws Exception{
        return digest(f,List.of("student","school_member_invite"));
    }
    private static List<String> digest(Fixture f,List<String> tables)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:tables){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var result=p.executeQuery()){result.next();out.add(result.getString(1));}
                }
            }
            try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from guardian_relationship x where school_id=? and student_id=?")){
                p.setObject(1,f.school());p.setObject(2,SIBLING);
                try(var result=p.executeQuery()){result.next();out.add(result.getString(1));}
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected guardian relationship wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var result=p.executeQuery()){result.next();return result.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a2770000-0000-4000-8000-%012d".formatted(n));}
}
