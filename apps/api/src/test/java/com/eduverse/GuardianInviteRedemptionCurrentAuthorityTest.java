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

/** Disposable PostgreSQL proof for current authority during typed guardian redemption. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(GuardianInviteRedemptionCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
class GuardianInviteRedemptionCurrentAuthorityTest {
    private static final UUID STUDENT=UUID.fromString("a7920000-0000-4000-8000-000000000001");
    private static final UUID SIBLING=UUID.fromString("a7920000-0000-4000-8000-000000000002");
    private static final String STAFF="synthetic-guardian-redeem-staff", GUARDIAN="synthetic-guardian-redeem-member";
    private static final String EMAIL="synthetic-guardian-redeem@example.test";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic guardian redemption only");};}}
    record Fixture(UUID school) {
        String issue(){return "/api/v1/schools/"+school+"/students/"+STUDENT+"/guardian-invites";}
        String redeem(){return "/api/v1/schools/"+school+"/member-invites/redeem";}
    }
    record Invite(UUID id,String token) {
        @Override public String toString(){return "SyntheticInvite[REDACTED]";}
    }

    @Test void exactVerifiedEmailRedemptionCreatesOnlyOneCurrentLinkAndDoesNotReopenRevocation()throws Exception {
        var f=fixture(false);
        var peer=fixture(false);
        var invite=issue(f);
        var peerInvite=issue(peer);
        var peerBefore=snapshot(peer);
        var before=snapshot(f);
        redeem(f,invite,"other@example.test",true).andExpect(status().isNotFound());
        redeem(f,invite,EMAIL,false).andExpect(status().isForbidden());
        redeem(peer,invite,EMAIL,true).andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        redeem(f,invite,EMAIL,true).andExpect(status().isNoContent()).andExpect(content().string(""));
        try(var c=db()){
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=? and subject=? and student_id=? and revoked_at is null",f.school(),GUARDIAN,STUDENT)).isEqualTo(1);
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=?",f.school())).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_membership where school_id=? and subject=? and active",f.school(),GUARDIAN)).isEqualTo(1);
            assertThat(count(c,"select count(*) from membership_role where school_id=? and subject=?",f.school(),GUARDIAN)).isZero();
            assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and guardian_student_id=? and redeemed_subject=? and redeemed_at is not null",f.school(),invite.id(),STUDENT,GUARDIAN)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and target_subject=? and action='school.guardian.linked' and resource_id=?",f.school(),GUARDIAN,GUARDIAN,STUDENT)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and target_subject=? and action='school.invite.redeemed' and resource_id=?",f.school(),GUARDIAN,GUARDIAN,invite.id())).isEqualTo(1);
        }
        var after=snapshot(f);
        redeem(f,invite,EMAIL,true).andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(after);
        // A separately issued current code for the same active link may be consumed,
        // but does not create another link or linked audit.
        var existing=issue(f);
        redeem(f,existing,EMAIL,true).andExpect(status().isNoContent());
        try(var c=db()){
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=?",f.school())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='school.guardian.linked'",f.school())).isEqualTo(1);
        }
        try(var c=db()){
            exec(c,"update guardian_relationship set revoked_at=now() where school_id=? and student_id=? and subject=?",f.school(),STUDENT,GUARDIAN);
        }
        var second=issue(f);
        var revoked=snapshot(f);
        redeem(f,second,EMAIL,true).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(revoked);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        // Independent exact same-member separate school remains redeemable.
        redeem(peer,peerInvite,EMAIL,true).andExpect(status().isNoContent());
    }

    @Test void guardianRelationshipWaitRollbackOnLateSchoolOrExistingMemberDeactivation()throws Exception {
        for(String lost:List.of("school","member")) late("relationship",lost,true);
    }
    @Test void guardianAuditWaitRollbackOnLateSchoolOrExistingMemberDeactivation()throws Exception {
        for(String lost:List.of("school","member")) late("audit",lost,true);
    }
    @Test void guardianAuditWaitRollbackNewMembershipWhenSchoolDeactivates()throws Exception {
        late("audit","school",false);
    }

    private void late(String wait,String lost,boolean existing)throws Exception {
        var f=fixture(existing);
        var peer=fixture(true);
        var invite=issue(f);
        issue(peer);
        var before=snapshot(f);
        var peerBefore=snapshot(peer);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            if(wait.equals("relationship"))
                exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))",
                    "eduverse:guardian:"+f.school()+":"+STUDENT+":"+GUARDIAN);
            else exec(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->redeem(f,invite,EMAIL,true).andReturn().getResponse());
            try{
                await(blocker,wait.equals("relationship")?"pg_advisory_xact_lock":"insert into audit_event");
                try(var owner=db()){
                    exec(owner,"set lock_timeout='5s'");
                    if(lost.equals("school"))exec(owner,"update school set active=false where id=?",f.school());
                    else exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),GUARDIAN);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_member_invite where school_id=? and id=? and redeemed_at is null and redeemed_subject is null",f.school(),invite.id())).isEqualTo(1);
            assertThat(count(c,"select count(*) from guardian_relationship where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from school_membership where school_id=? and subject=?",f.school(),GUARDIAN)).isEqualTo(existing?1:0);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action in ('school.guardian.linked','school.invite.redeemed')",f.school())).isZero();
            if(lost.equals("school"))exec(c,"update school set active=true where id=?",f.school());
            else exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),GUARDIAN);
        }
        redeem(f,invite,EMAIL,true).andExpect(status().isNoContent()).andExpect(content().string(""));
    }

    private Invite issue(Fixture f)throws Exception {
        var body=json.readTree(mvc.perform(post(f.issue()).with(jwt().jwt(j->j.subject(STAFF))).contentType(MediaType.APPLICATION_JSON)
            .content(json.createObjectNode().put("email",EMAIL).toString()))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
        return new Invite(UUID.fromString(body.path("id").asText()),body.path("token").asText());
    }
    private ResultActions redeem(Fixture f,Invite invite,String email,boolean verified)throws Exception{
        return mvc.perform(post(f.redeem()).with(jwt().jwt(j->j.subject(GUARDIAN).claim("email",email).claim("email_verified",verified)))
            .contentType(MediaType.APPLICATION_JSON).content(json.createObjectNode().put("token",invite.token()).toString()));
    }
    private static Fixture fixture(boolean existing)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic guardian redemption','#164E63','UTC','en-IN',false)",school,"synthetic-guardian-redeem-"+school);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-REDEEM-TARGET','Synthetic target'),(?,?,'SYN-REDEEM-SIBLING','Synthetic sibling')",school,STUDENT,school,SIBLING);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,STAFF);
            if(existing)exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,GUARDIAN);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic guardian manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,STAFF,role);
            for(String permission:List.of("students.read","students.guardians.manage"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            c.commit();return new Fixture(school);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            List<String> result=new ArrayList<>();
            for(String table:List.of("school_member_invite","audit_event","student","guardian_relationship","student_account","membership_role")){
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
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and usename='edu_app' and datname=current_database() and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked guardian redemption");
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
