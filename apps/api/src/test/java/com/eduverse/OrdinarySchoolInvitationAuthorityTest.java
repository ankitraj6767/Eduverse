package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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

/** Ordinary verified-email member invitations only; never provisions a real account. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(OrdinarySchoolInvitationAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class OrdinarySchoolInvitationAuthorityTest {
    private static final String ACTOR="synthetic-ordinary-invite-manager",PEER="synthetic-ordinary-invite-peer";
    private static final String RECIPIENT="synthetic-ordinary-recipient@example.test";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic ordinary invite only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(){return "/api/v1/schools/"+school+"/member-invites";}
    }

    @Test void ordinaryIssueAndRevokePreserveExistingShapeAndExactTenant()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);
        var id=issued(f);var peerId=issued(peer);
        revoke(peer.path(),id,ACTOR).andExpect(status().isForbidden());
        revoke(f.path(),peerId,ACTOR).andExpect(status().isNotFound());
        revoke(f.path(),id,ACTOR).andExpect(status().isNoContent()).andExpect(content().string(""));
        revoke(f.path(),id,ACTOR).andExpect(status().isNotFound());
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is not null and redeemed_at is null",f.school(),id)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is null and redeemed_at is null",peer.school(),peerId)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='school.invite.issued' and resource_id=? and actor_subject=?",f.school(),id,f.actor())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='school.invite.revoked' and resource_id=? and actor_subject=?",f.school(),id,f.actor())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",peer.school())).isEqualTo(1);
        }
    }

    @Test void waitingOrdinaryIssueRollsBackInviteAndAuditAfterCurrentGrantOrMembershipLoss()throws Exception{
        for(boolean revokeRole:new boolean[]{true,false}){
            var f=fixture(ACTOR);var peer=fixture(PEER);var peerId=issued(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                // The ordinary insert already ran when its exact audit insert
                // is blocked. Release after authority is removed out of band.
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->issue(f.path(),f.actor()).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    lose(f,revokeRole);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("\"token\"","\"expiresAt\"",RECIPIENT);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_member_invite where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is null",peer.school(),peerId)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",peer.school())).isEqualTo(1);
            }
        }
    }

    @Test void waitingOrdinaryRevokeRollsBackPendingStatusAndAuditAfterCurrentAuthorityLoss()throws Exception{
        for(boolean revokeRole:new boolean[]{true,false}){
            var f=fixture(ACTOR);var id=issued(f);var peer=fixture(PEER);var peerId=issued(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->revoke(f.path(),id,f.actor()).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    lose(f,revokeRole);
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is null and redeemed_at is null",f.school(),id)).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_member_invite where school_id=?",f.school())).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action='school.invite.issued' and resource_id=?",f.school(),id)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and revoked_at is null",peer.school(),peerId)).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",peer.school())).isEqualTo(1);
            }
        }
    }

    private ResultActions issue(String path,String actor)throws Exception{
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"email\":\""+RECIPIENT+"\"}"));
    }
    private ResultActions revoke(String path,UUID id,String actor)throws Exception{
        return mvc.perform(delete(path+"/"+id).with(jwt().jwt(j->j.subject(actor))));
    }
    private UUID issued(Fixture f)throws Exception{
        var result=json.readTree(issue(f.path(),f.actor()).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString());
        assertThat(result.size()).isEqualTo(3);
        assertThat(result.path("token").asText().matches("[A-Za-z0-9_-]{43}")).isTrue();
        assertThat(result.path("expiresAt").isTextual()).isTrue();
        return UUID.fromString(result.path("id").asText());
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic invitations','#164E63','UTC','en-IN',false)",school,"synthetic-ordinary-invite-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic role manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.roles.manage')",school,role);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void lose(Fixture f,boolean revokeRole)throws Exception{
        try(var c=db()){
            if(revokeRole)exec(c,"delete from role_permission where school_id=? and role_id=? and permission='schools.roles.manage'",f.school(),f.role());
            else exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked ordinary invite audit");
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
}
