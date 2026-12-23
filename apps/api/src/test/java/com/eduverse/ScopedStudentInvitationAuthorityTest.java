package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Current same-school typed invitation authority, without redemption, roles or real delivery. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ScopedStudentInvitationAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ScopedStudentInvitationAuthorityTest {
    private static final UUID STUDENT=id(1), SIBLING=id(2);
    private static final String ACTOR="synthetic-scoped-invite-manager", PEER="synthetic-scoped-invite-peer";
    private static final String READ="students.read", RECIPIENT="synthetic-scoped-invite-recipient@example.test";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic scoped invitation only");};}}
    enum Type {
        GUARDIAN("guardian-invites","students.guardians.manage","school.guardian-invite.issued","school.guardian-invite.revoked"),
        STUDENT_ACCOUNT("account-invites","students.accounts.manage","school.student-account.invite-issued","school.student-account.invite-revoked");
        final String path,permission,issuedAudit,revokedAudit;
        Type(String path,String permission,String issuedAudit,String revokedAudit){
            this.path=path;this.permission=permission;this.issuedAudit=issuedAudit;this.revokedAudit=revokedAudit;
        }
        Type other(){return this==GUARDIAN?STUDENT_ACCOUNT:GUARDIAN;}
    }
    record Fixture(UUID school,UUID role,String actor){
        String path(Type type,UUID student){return "/api/v1/schools/"+school+"/students/"+student+"/"+type.path;}
    }

    @Test void typedIssueAndRevokeKeepExactStudentKindTenantAndPendingSemantics()throws Exception{
        var f=fixture(ACTOR,List.of(READ,Type.GUARDIAN.permission,Type.STUDENT_ACCOUNT.permission));
        var peer=fixture(PEER,List.of(READ,Type.GUARDIAN.permission,Type.STUDENT_ACCOUNT.permission));
        var peerBefore=snapshot(peer);
        for(Type type:Type.values()){
            var noRead=fixture(ACTOR,List.of(type.permission));
            issue(noRead.path(type,STUDENT),ACTOR).andExpect(status().isForbidden());
            var noManager=fixture(ACTOR,List.of(READ,type.other().permission));
            issue(noManager.path(type,STUDENT),ACTOR).andExpect(status().isForbidden());
            var id=issued(f,type);
            issue(f.path(type,UUID.randomUUID()),ACTOR).andExpect(status().isNotFound());
            issue(peer.path(type,STUDENT),ACTOR).andExpect(status().isForbidden());
            revoke(f.path(type,SIBLING),id,ACTOR).andExpect(status().isNotFound());
            revoke(f.path(type.other(),STUDENT),id,ACTOR).andExpect(status().isNotFound());
            revoke(peer.path(type,STUDENT),id,ACTOR).andExpect(status().isForbidden());
            revoke(f.path(type,STUDENT),id,ACTOR).andExpect(status().isNoContent()).andExpect(content().string(""));
            revoke(f.path(type,STUDENT),id,ACTOR).andExpect(status().isNotFound());
            try(var c=db()){
                String typed=type==Type.GUARDIAN?"guardian_student_id=? and student_account_student_id is null":
                    "student_account_student_id=? and guardian_student_id is null";
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and "+typed+
                    " and bootstrap_owner_role_id is null and redeemed_at is null and revoked_at is not null",f.school(),id,STUDENT)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action=? and resource_id=? and actor_subject=?",f.school(),type.issuedAudit,id,ACTOR)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action=? and resource_id=? and actor_subject=?",f.school(),type.revokedAudit,id,ACTOR)).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_member_invite where school_id=?",noRead.school())).isZero();
                assertThat(count(c,"select count(*) from school_member_invite where school_id=?",noManager.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",noRead.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",noManager.school())).isZero();
            }
        }
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_member_invite where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(4);
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from student_account where school_id=?",f.school())).isZero();
        }
    }

    @Test void waitingTypedIssueRollsBackInvitationAndAuditAfterCurrentDualGrantOrMembershipLoss()throws Exception{
        for(Type type:Type.values())for(String lost:List.of(READ,type.permission,"membership")){
            var f=fixture(ACTOR,List.of(READ,type.permission));
            var peer=fixture(PEER,List.of(READ,type.permission));issued(peer,type);
            var before=snapshot(f);var peerBefore=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                // New invite row has already been inserted before this exact audit wait.
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->issue(f.path(type,STUDENT),ACTOR).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    lose(f,lost);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("\"token\"","\"expiresAt\"",RECIPIENT);
            }
            assertThat(snapshot(f)).isEqualTo(before);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void waitingTypedRevokeLeavesOriginalPendingInvitationAndAuditAfterCurrentAuthorityLoss()throws Exception{
        for(Type type:Type.values())for(String lost:List.of(READ,type.permission,"membership")){
            var f=fixture(ACTOR,List.of(READ,type.permission));var invite=issued(f,type);
            var peer=fixture(PEER,List.of(READ,type.permission));issued(peer,type);
            var before=snapshot(f);var peerBefore=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                // Existing typed invitation update has already occurred before the audit wait.
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->revoke(f.path(type,STUDENT),invite,ACTOR).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    lose(f,lost);
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and redeemed_at is null and revoked_at is null",f.school(),invite)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action=? and resource_id=? and actor_subject=?",f.school(),type.issuedAudit,invite,ACTOR)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
            }
        }
    }

    private ResultActions issue(String path,String actor)throws Exception{
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"email\":\""+RECIPIENT+"\"}"));
    }
    private ResultActions revoke(String path,UUID invite,String actor)throws Exception{
        return mvc.perform(delete(path+"/"+invite).with(jwt().jwt(j->j.subject(actor))));
    }
    private UUID issued(Fixture f,Type type)throws Exception{
        var body=json.readTree(issue(f.path(type,STUDENT),f.actor()).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
        assertThat(body.size()).isEqualTo(3);
        assertThat(body.path("token").asText().matches("[A-Za-z0-9_-]{43}")&&body.path("expiresAt").isTextual()).isTrue();
        return UUID.fromString(body.path("id").asText());
    }
    private static Fixture fixture(String actor,List<String> permissions)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic scoped invitations','#164E63','UTC','en-IN',false)",school,"synthetic-scoped-invite-"+school);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-INVITE-TARGET','Synthetic target'),(?,?,'SYN-INVITE-SIBLING','Synthetic sibling')",school,STUDENT,school,SIBLING);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic scoped manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static void lose(Fixture f,String lost)throws Exception{
        try(var c=db()){
            if(lost.equals("membership"))exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            else exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            List<String> result=new ArrayList<>();
            for(String table:List.of("school_member_invite","audit_event","student","guardian_relationship","student_account")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());
                    try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked scoped invite audit");
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1490000-0000-4000-8000-%012d".formatted(n));}
}
