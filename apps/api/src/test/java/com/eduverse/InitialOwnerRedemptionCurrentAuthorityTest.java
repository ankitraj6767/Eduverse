package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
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

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(InitialOwnerRedemptionCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class InitialOwnerRedemptionCurrentAuthorityTest {
    private static final String OWNER="synthetic-bootstrap-current-owner", OPERATOR="synthetic-bootstrap-current-operator",
        PEER="synthetic-bootstrap-current-peer", EMAIL="synthetic-bootstrap-owner@example.invalid",
        WRONG="another-synthetic-owner@example.invalid";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID invite,UUID role,String token){
        String path(){return "/api/v1/schools/"+school+"/member-invites/redeem";}
    }

    @Test void exactVerifiedOwnerClaimPreservesProtectedRoleAndOneTimeReceipt()throws Exception{
        for(boolean existing:List.of(false,true)){
            var f=fixture(existing,false);var peer=fixture(false,false);
            var before=stored(f);var peerBefore=stored(peer);var roleBefore=roleRows(f);
            assertDenied(redeem(f,OWNER,EMAIL,false,f.token()),403,f);
            assertDenied(redeem(f,OWNER,WRONG,true,f.token()),404,f);
            assertDenied(redeem(peer,OWNER,EMAIL,true,f.token()),404,peer);
            assertDenied(redeem(f,OWNER,EMAIL,true,peer.token()),404,f);
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            var response=redeem(f,OWNER,EMAIL.substring(0,EMAIL.indexOf('@')+1)+"EXAMPLE.INVALID",true,f.token()).andReturn().getResponse();
            assertThat(response.getStatus()).isEqualTo(204);assertThat(response.getContentAsByteArray()).isEmpty();
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_membership where school_id=? and subject=? and active",f.school(),OWNER)).isOne();
                assertThat(count(c,"select count(*) from school_membership where school_id=?",f.school())).isOne();
                assertThat(count(c,"select count(*) from membership_role where school_id=? and subject=? and role_id=?",f.school(),OWNER,f.role())).isOne();
                assertThat(count(c,"select count(*) from membership_role where school_id=?",f.school())).isOne();
                assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and bootstrap_owner_role_id=? and redeemed_subject=? and redeemed_at is not null and revoked_at is null",f.school(),f.invite(),f.role(),OWNER)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and target_subject=? and action='platform.owner.bootstrap-redeemed' and resource_id=?",f.school(),OWNER,OWNER,f.role())).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and target_subject=? and action='school.invite.redeemed' and resource_id=?",f.school(),OWNER,OWNER,f.invite())).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(2);
                assertThat(count(c,"select count(*) from school where id=? and active and not public_enabled",f.school())).isOne();
                assertThat(count(c,"select count(*) from school_membership where school_id=? and subject in (?,?)",f.school(),OPERATOR,PEER)).isZero();
            }
            var claimed=stored(f);
            assertDenied(redeem(f,OWNER,EMAIL,true,f.token()),404,f);
            assertThat(stored(f)).isEqualTo(claimed);assertThat(roleRows(f)).isEqualTo(roleBefore);
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void ineligibleExpiredOrDisabledMembershipDoesNotConsumeBootstrap()throws Exception{
        var expired=fixture(false,true);var disabled=fixture(true,false);var peer=fixture(false,false);
        try(var c=db()){execute(c,"update school_membership set active=false where school_id=? and subject=?",disabled.school(),OWNER);}
        var expiredBefore=stored(expired);var disabledBefore=stored(disabled);var peerBefore=stored(peer);
        assertDenied(redeem(expired,OWNER,EMAIL,true,expired.token()),404,expired);
        assertDenied(redeem(disabled,OWNER,EMAIL,true,disabled.token()),403,disabled);
        assertThat(stored(expired)).isEqualTo(expiredBefore);assertThat(stored(disabled)).isEqualTo(disabledBefore);
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualProtectedRoleAndAuditWaitRollbackIfSchoolBecomesUnavailable()throws Exception{
        for(String phase:List.of("role","audit")){
            var f=fixture(false,false);var peer=fixture(false,false);
            var before=stored(f);var peerBefore=stored(peer);
            var result=afterWait(f,phase,c->execute(c,"update school set active=false where id=?",f.school()));
            assertDenied(result,404,f);
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school where id=? and not active and not public_enabled",f.school())).isOne();
                assertThat(count(c,"select count(*) from school_membership where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from membership_role where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            }
        }
    }

    @Test void actualProtectedRoleAndAuditWaitRollbackIfExistingMembershipIsDisabled()throws Exception{
        for(String phase:List.of("role","audit")){
            var f=fixture(true,false);var peer=fixture(false,false);
            var before=protectedRows(f);var peerBefore=stored(peer);
            var result=afterWait(f,phase,c->execute(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),OWNER));
            assertDenied(result,403,f);
            assertThat(protectedRows(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_membership where school_id=? and subject=? and not active",f.school(),OWNER)).isOne();
                assertThat(count(c,"select count(*) from school_membership where school_id=?",f.school())).isOne();
                assertThat(count(c,"select count(*) from membership_role where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
                assertThat(count(c,"select count(*) from school where id=? and active and not public_enabled",f.school())).isOne();
            }
        }
    }

    @FunctionalInterface interface SyntheticChange{void apply(Connection blocker)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse afterWait(Fixture f,String phase,SyntheticChange change)throws Exception{
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            execute(blocker,phase.equals("role")?"lock table membership_role in access exclusive mode":"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->redeem(f,OWNER,EMAIL,true,f.token()).andReturn().getResponse());
            try{
                await(observer,pid,phase.equals("role")?"%insert into membership_role%":"%insert into audit_event%",pending);
                change.apply(blocker);blocker.commit();
            }finally{blocker.rollback();}
            return pending.get(30,TimeUnit.SECONDS);
        }
    }
    private ResultActions redeem(Fixture f,String subject,String email,boolean verified,String token)throws Exception{
        return mvc.perform(post(f.path()).contentType(MediaType.APPLICATION_JSON)
            .content(json.createObjectNode().put("token",token).toString())
            .with(jwt().jwt(j->j.subject(subject).claim("email",email).claim("email_verified",verified))));
    }
    private void assertDenied(ResultActions result,int status,Fixture f)throws Exception{assertDenied(result.andReturn().getResponse(),status,f);}
    private void assertDenied(org.springframework.mock.web.MockHttpServletResponse response,int status,Fixture f)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);
        assertThat(json.readTree(response.getContentAsByteArray())).isEqualTo(json.createObjectNode()
            .put("type","about:blank").put("title",status==403?"Forbidden":"Not Found").put("status",status).put("instance",f.path()));
    }

    private static Fixture fixture(boolean existing,boolean expired)throws Exception{
        UUID school=UUID.randomUUID(),invite=UUID.randomUUID(),role=UUID.randomUUID();
        String token=Base64.getUrlEncoder().withoutPadding().encodeToString(
            MessageDigest.getInstance("SHA-256").digest(school.toString().getBytes(StandardCharsets.UTF_8)));
        String hash=HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.US_ASCII)));
        try(var c=db()){
            c.setAutoCommit(false);
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic initial owner','#164E63','UTC','en-IN',false)",school,"synth-owner-claim-"+school);
            execute(c,"insert into school_role(school_id,id,label) values (?,?,'School owner')",school,role);
            for(String permission:List.of("schools.roles.manage","students.read"))
                execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            execute(c,"insert into school_member_invite(school_id,id,email,token_hash,bootstrap_owner_role_id,expires_at) values (?,?,?,?,?,clock_timestamp()+? * interval '1 hour')",school,invite,EMAIL,hash,role,expired?-1:24);
            if(existing)execute(c,"insert into school_membership(school_id,subject,active) values (?,?,true)",school,OWNER);
            c.commit();
        }
        return new Fixture(school,invite,role,token);
    }
    private static List<String> stored(Fixture f)throws Exception{
        return digest(f,List.of("school_member_invite","school_membership","membership_role","school_role","role_permission","audit_event"));
    }
    private static List<String> protectedRows(Fixture f)throws Exception{
        return digest(f,List.of("school_member_invite","membership_role","school_role","role_permission","audit_event"));
    }
    private static List<String> roleRows(Fixture f)throws Exception{return digest(f,List.of("school_role","role_permission"));}
    private static List<String> digest(Fixture f,List<String> tables)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:tables){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var result=p.executeQuery()){result.next();out.add(result.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected initial owner redemption wait: "+marker);
            Thread.sleep(50);execute(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var result=p.executeQuery()){result.next();return result.getLong(1);}}
    }
}
