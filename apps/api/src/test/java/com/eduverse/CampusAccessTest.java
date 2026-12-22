package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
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
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(CampusAccessTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CampusAccessTest {
    private static final UUID A=id(1),B=id(2),OFF=id(3),ROLE_READ=id(4),ROLE_MANAGE=id(5),ROLE_BROAD=id(6),ROLE_CAT_WRITE=id(7);
    private static final UUID FIRST=id(11),PEER=id(12),LIFE=id(13),WAIT=id(14),DISABLED=id(15),RETIRING=id(16),FOREIGN=id(17),READ_WAIT=id(18),JOINT=id(19);
    private static final String ADMIN="campus-access-fixture-admin",DUAL="campus-access-fixture-dual",
        OTHER="campus-access-fixture-other",ROTATING="campus-access-fixture-rotating",RACER="campus-access-fixture-racer",
        FOREIGN_MEMBER="campus-access-fixture-foreign-member",READ_RACER="campus-access-fixture-read-racer",
        BROAD_ONLY="campus-access-fixture-broad-only";
    private static final String SHIFT_MANAGER="campus-access-fixture-shift-manager", SHIFT_TARGET="campus-access-fixture-shift-target";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder fixtureDecoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @BeforeAll void seed()throws Exception{
        for(var school:new UUID[]{A,B,OFF}) {
            write("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','campus-access-fixture-%s','Synthetic grant school','#164E63','UTC','en-IN',false)
                """.formatted(school,school.toString().substring(34)),school);
            module(school,"campuses",true);
            for(var actor:new String[]{ADMIN,DUAL,OTHER,ROTATING,RACER,BROAD_ONLY,READ_RACER,SHIFT_MANAGER,SHIFT_TARGET})
                write("insert into school_membership(school_id,subject) values ('%s','%s')".formatted(school,actor),school);
            if(school.equals(B)) write("insert into school_membership(school_id,subject) values ('%s','%s')"
                .formatted(school,FOREIGN_MEMBER),school);
            role(school,ROLE_READ,"Synthetic assigned read","campus_access.assigned.read",ADMIN,DUAL,OTHER,ROTATING,RACER,READ_RACER,SHIFT_TARGET);
            role(school,ROLE_MANAGE,"Synthetic grant manager","campus_access.grants.manage",ADMIN,SHIFT_MANAGER);
            role(school,ROLE_BROAD,"Synthetic broad catalogue viewer","campuses.directory.read",BROAD_ONLY,DUAL);
            role(school,ROLE_CAT_WRITE,"Synthetic broad catalogue writer","campuses.directory.manage",ADMIN);
            if(!school.equals(OFF))module(school,"campus_access",true);
        }
        for(var campus:new UUID[]{FIRST,PEER,LIFE,WAIT,RETIRING,READ_WAIT,JOINT}) campus(A,campus,"Synthetic Cedar campus");
        campus(B,FIRST,"Synthetic Willow campus"); campus(B,FOREIGN,"Synthetic foreign campus");
        campus(OFF,DISABLED,"Synthetic disabled campus");
    }

    @Test void exactAssignedReadNeverFallsBackToBroadAndDoesNotChangeDirectory()throws Exception{
        mvc.perform(get(assigned(A,FIRST))).andExpect(status().isUnauthorized());
        req(get(detail(A,PEER)),DUAL).andExpect(status().isOk());
        req(get(assigned(A,PEER)),DUAL).andExpect(status().isNotFound());
        req(get(assigned(A,FIRST)),BROAD_ONLY).andExpect(status().isForbidden());
        req(post(review(A,FIRST)),DUAL,intent(DUAL,id(20))).andExpect(status().isForbidden());
        req(post(review(A,FIRST)),ADMIN,intent(ADMIN,id(20))).andExpect(status().isForbidden());
        req(post(review(A,FIRST)),ADMIN,intent(FOREIGN_MEMBER,id(20))).andExpect(status().isNotFound());
        req(post(grants(A,FIRST)),DUAL,issue(DUAL,id(20))).andExpect(status().isForbidden());
        req(post(grants(A,FIRST)),ADMIN,issue(ADMIN,id(20))).andExpect(status().isForbidden());
        req(post(grants(A,FIRST)),ADMIN,issue(FOREIGN_MEMBER,id(20))).andExpect(status().isNotFound());
        req(post(grants(A,FIRST)),ADMIN,issue(BROAD_ONLY,id(20))).andExpect(status().isNotFound());
        req(post(grants(A,FOREIGN)),ADMIN,issue(DUAL,id(20))).andExpect(status().isNotFound());
        var firstBody=reviewed(A,FIRST,DUAL,id(20));
        assertThat(number(fixture(),A,"select count(*) from audit_event where school_id=? and resource_id=?",A,id(20))).isZero();
        assertThat(appCount(A,id(20))).isZero();
        req(post(grants(B,FIRST)),ADMIN,firstBody).andExpect(status().isConflict());
        req(post(grants(A,PEER)),ADMIN,firstBody).andExpect(status().isConflict());
        receipt(req(post(grants(A,FIRST)),ADMIN,firstBody).andExpect(status().isCreated()),id(20),false);
        var visible=body(req(get(assigned(A,FIRST)),DUAL).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        var keys=new java.util.ArrayList<String>();visible.fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","code","label");
        assertThat(visible.get("label").asText()).isEqualTo("Synthetic Cedar campus");
        req(get(assigned(A,FIRST)),OTHER).andExpect(status().isNotFound());
        req(get(assigned(B,FIRST)),DUAL).andExpect(status().isNotFound());
        req(get(detail(B,FIRST)),DUAL).andExpect(status().isOk()).andExpect(jsonPath("$.label").value("Synthetic Willow campus"));
        req(get(grants(A,FIRST)),ADMIN).andExpect(status().isMethodNotAllowed());
        req(get("/api/v1/schools/"+A+"/my-campus-access"),DUAL).andExpect(status().isNotFound());
        assertThat(appCount(null,id(20))).isZero();
        assertThat(appCount(B,id(20))).isZero();
        assertThat(appCount(A,id(20))).isEqualTo(1);
    }

    @Test void operationReplayAndRevocationAreExactTerminalAndAuditOnce()throws Exception{
        var campus=PEER;var op=id(21);
        var reviewed=reviewed(A,campus,OTHER,op);
        receipt(req(post(grants(A,campus)),ADMIN,reviewed).andExpect(status().isCreated()),op,false);
        receipt(req(post(grants(A,campus)),ADMIN,reviewed).andExpect(status().isOk()),op,false);
        req(post(grants(A,campus)),ADMIN,reviewed(A,campus,DUAL,op)).andExpect(status().isConflict());
        req(post(grants(A,campus)),ADMIN,reviewed(A,campus,OTHER,id(22))).andExpect(status().isConflict());
        req(put(revoke(B,campus,op)),ADMIN).andExpect(status().isNotFound());
        req(put(revoke(A,FIRST,op)),ADMIN).andExpect(status().isNotFound());
        req(put(revoke(A,campus,op)),OTHER).andExpect(status().isForbidden());
        receipt(req(put(revoke(A,campus,op)),ADMIN).andExpect(status().isOk()),op,true);
        receipt(req(put(revoke(A,campus,op)),ADMIN).andExpect(status().isOk()),op,true);
        receipt(req(post(grants(A,campus)),ADMIN,reviewed).andExpect(status().isOk()),op,true);
        req(get(assigned(A,campus)),OTHER).andExpect(status().isNotFound());
        receipt(req(post(grants(A,campus)),ADMIN,reviewed(A,campus,OTHER,id(22))).andExpect(status().isCreated()),id(22),false);
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
        assertThat(audit(A,op,"campus.access.revoked")).isEqualTo(1);
        try(var c=app();var s=c.createStatement()){
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+A+"',true)");
            assertThatThrownBy(()->s.execute("update school_campus_access_grant set revoked_at=null where id='"+op+"'"))
                .isInstanceOf(SQLException.class).hasMessageContaining("Invalid campus grant revocation");
        }
    }

    @Test void noOldGrantReappearsWhenMembershipSuspensionWasNotObserved()throws Exception{
        var op=id(23);var fresh=id(24);
        var old=reviewed(A,LIFE,ROTATING,op);
        var unusedOld=reviewed(A,LIFE,DUAL,id(30));
        receipt(req(post(grants(A,LIFE)),ADMIN,old).andExpect(status().isCreated()),op,false);
        req(get(assigned(A,LIFE)),ROTATING).andExpect(status().isOk());
        write(activity(A,ROTATING,true),A); // No state change, no rotation.
        req(get(assigned(A,LIFE)),ROTATING).andExpect(status().isOk());
        assertThat(generation(A,ROTATING)).isNull();
        // Both changes commit unobserved in one separate transaction.
        write(activity(A,ROTATING,false)+";"+activity(A,ROTATING,true),A);
        assertThat(generation(A,ROTATING)).isNotNull();
        // No issue ever ran for this independently reviewed member and operation.
        write(activity(A,DUAL,false)+";"+activity(A,DUAL,true),A);
        req(post(grants(A,LIFE)),ADMIN,unusedOld).andExpect(status().isConflict());
        assertThat(appCount(A,id(30))).isZero();
        assertThat(audit(A,id(30),"campus.access.granted")).isZero();
        req(get(assigned(A,LIFE)),ROTATING).andExpect(status().isNotFound());
        req(post(grants(A,LIFE)),ADMIN,old).andExpect(status().isConflict());
        req(post(grants(A,LIFE)),ADMIN,reviewed(A,LIFE,ROTATING,op)).andExpect(status().isConflict());
        receipt(req(post(grants(A,LIFE)),ADMIN,reviewed(A,LIFE,ROTATING,fresh)).andExpect(status().isCreated()),fresh,false);
        req(get(assigned(A,LIFE)),ROTATING).andExpect(status().isOk());
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
        assertThat(audit(A,fresh,"campus.access.granted")).isEqualTo(1);
        try(var c=app();var s=c.createStatement()){
            assertThatThrownBy(()->s.execute(activity(A,ROTATING,false))).isInstanceOf(SQLException.class)
                .hasMessageContaining("permission denied");
        }
    }

    @Test void twoOptInsTemporaryPermissionLossAndRetirementAreIndependent()throws Exception {
        var op=id(25);var retireOp=id(26);
        req(get(assigned(OFF,DISABLED)),DUAL).andExpect(status().isForbidden());
        req(post(grants(OFF,DISABLED)),ADMIN,issue(DUAL,op)).andExpect(status().isForbidden());
        req(get(detail(OFF,DISABLED)),DUAL).andExpect(status().isOk());
        try {
            module(OFF,"campus_access",true);
            module(OFF,"campuses",false);
            req(get(assigned(OFF,DISABLED)),DUAL).andExpect(status().isForbidden());
            module(OFF,"campuses",true);
            receipt(req(post(grants(OFF,DISABLED)),ADMIN,reviewed(OFF,DISABLED,DUAL,op)).andExpect(status().isCreated()),op,false);
            module(OFF,"campus_access",false);
            req(get(assigned(OFF,DISABLED)),DUAL).andExpect(status().isForbidden());
            req(get(detail(OFF,DISABLED)),DUAL).andExpect(status().isOk());
            module(OFF,"campus_access",true);
            req(get(assigned(OFF,DISABLED)),DUAL).andExpect(status().isOk());
        } finally {module(OFF,"campus_access",false);module(OFF,"campuses",true);}
        var retireBody=reviewed(A,RETIRING,RACER,retireOp);
        receipt(req(post(grants(A,RETIRING)),ADMIN,retireBody).andExpect(status().isCreated()),retireOp,false);
        req(put(detail(A,RETIRING)+"/retirement"),ADMIN,"{\"expectedRevision\":0}").andExpect(status().isOk());
        req(get(assigned(A,RETIRING)),RACER).andExpect(status().isNotFound());
        req(post(grants(A,RETIRING)),ADMIN,retireBody).andExpect(status().isConflict());
        receipt(req(put(revoke(A,RETIRING,retireOp)),ADMIN).andExpect(status().isOk()),retireOp,true);
    }

    @Test void canonicalInputAndRoleLossWhileReadingAfterLocksDenyWithoutLabels()throws Exception {
        String valid=id(27).toString();
        for(var invalid:new String[]{
            "{\"subject\":\""+DUAL+"\",\"subject\":\""+DUAL+"\",\"operationId\":\""+valid+"\"}",
            "{\"subject\":9,\"operationId\":\""+valid+"\"}",issue(DUAL,id(27))+" {}",issue(DUAL,new UUID(0,0)),intent(DUAL,id(27)),issue(DUAL,id(27),"A".repeat(64)),
            "{\"subject\":\" "+DUAL+"\",\"operationId\":\""+valid+"\"}",
            "{\"subject\":\""+DUAL+"\",\"operationId\":\""+valid.toUpperCase(java.util.Locale.ROOT)+"\"}"})
            req(post(grants(A,READ_WAIT)),ADMIN,invalid).andExpect(status().isBadRequest());
        req(post(review(A,READ_WAIT)),ADMIN,intent(DUAL,id(27))+" {}").andExpect(status().isBadRequest());
        req(get("/api/v1/schools/"+A+"/my-campus-access/1-1-1-1-1"),DUAL).andExpect(status().isBadRequest());
        req(put(revoke(A,READ_WAIT,id(27))),ADMIN,"{}").andExpect(status().isBadRequest());
        receipt(req(post(grants(A,READ_WAIT)),ADMIN,reviewed(A,READ_WAIT,READ_RACER,id(27))).andExpect(status().isCreated()),id(27),false);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()){
            beginScope(blocker,A);
            int pid=pid(blocker);
            try(var p=blocker.prepareStatement("select id from school_campus where school_id=? and id=? for update")){
                p.setObject(1,A);p.setObject(2,READ_WAIT);p.executeQuery().close();
            }
            var pending=pool.submit(()->req(get(assigned(A,READ_WAIT)),READ_RACER).andReturn().getResponse());
            try {
                awaitLock(pid,"%school_campus%for share%");
                write("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(A,READ_RACER,ROLE_READ),A);
            }finally{blocker.rollback();}
            var result=pending.get(10,TimeUnit.SECONDS);
            assertThat(result.getStatus()).isEqualTo(403);
            assertThat(result.getContentAsString()).doesNotContain("Synthetic Cedar campus");
        }
        write("insert into membership_role values ('%s','%s','%s')".formatted(A,READ_RACER,ROLE_READ),A);
        req(get(assigned(A,READ_WAIT)),READ_RACER).andExpect(status().isOk());
        assertThat(audit(A,id(27),"campus.access.granted")).isEqualTo(1);
    }

    @Test void targetGenerationChangingDuringInsertWaitCannotCommitOldGrant()throws Exception{
        String target="campus-access-fixture-insert-racer";
        write("insert into school_membership(school_id,subject) values ('%s','%s'); insert into membership_role values ('%s','%s','%s')"
            .formatted(A,target,A,target,ROLE_READ),A);
        var op=id(28);
        String pendingIssue=reviewed(A,WAIT,target,op);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture();var s=blocker.createStatement()){
            beginScope(blocker,A);
            int pid=pid(blocker);
            // Force the FK's referenced membership key-share to wait while
            // both activity changes are still invisible to the candidate snapshot.
            s.executeQuery("select subject from school_membership where school_id='%s' and subject='%s' for update".formatted(A,target)).close();
            s.execute(activity(A,target,false)+";"+activity(A,target,true));
            var pending=pool.submit(()->req(post(grants(A,WAIT)),ADMIN,pendingIssue).andReturn().getResponse().getStatus());
            try{
                // PostgreSQL defaults to a 1 KiB visible query prefix; the
                // long joint proof CTEs precede INSERT. Only the FK statement
                // (not the preceding plain CTE SELECT) can wait on this exact row.
                awaitLock(pid,"with candidate as (%");
                blocker.commit();
            }finally{if(!blocker.isClosed())blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(appCount(A,op)).isZero();
        assertThat(audit(A,op,"campus.access.granted")).isZero();
        req(post(grants(A,WAIT)),ADMIN,pendingIssue).andExpect(status().isConflict());
        req(get(assigned(A,WAIT)),target).andExpect(status().isNotFound());
        receipt(req(post(grants(A,WAIT)),ADMIN,reviewed(A,WAIT,target,id(29))).andExpect(status().isCreated()),id(29),false);
        req(get(assigned(A,WAIT)),target).andExpect(status().isOk());
    }

    @Test void replayReprovesJointAuthorizationAfterAtomicAuthorityTransfer()throws Exception{
        var op=id(31);
        var payload=reviewed(A,JOINT,SHIFT_TARGET,op);
        receipt(req(post(grants(A,JOINT)),SHIFT_MANAGER,payload).andExpect(status().isCreated()),op,false);
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()){
            beginScope(blocker,A);
            int pid=pid(blocker);
            try(var p=blocker.prepareStatement("select id from school_campus_access_grant where school_id=? and campus_id=? and id=? for update")){
                p.setObject(1,A);p.setObject(2,JOINT);p.setObject(3,op);
                p.executeQuery().close();
            }
            var pending=pool.submit(()->req(post(grants(A,JOINT)),SHIFT_MANAGER,payload).andReturn().getResponse());
            try{
                awaitLock(pid,"%school_campus_access_grant%for update%");
                // A phase with only the reviewer authorized atomically yields
                // to one with only the target entitled. Neither pair is joint.
                String dropTarget="delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(A,SHIFT_TARGET,ROLE_READ);
                write(dropTarget,A);
                write("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s';"
                    .formatted(A,SHIFT_MANAGER,ROLE_MANAGE)+"insert into membership_role values ('%s','%s','%s')"
                    .formatted(A,SHIFT_TARGET,ROLE_READ),A);
            }finally{blocker.rollback();}
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            assertThat(denied.getContentAsString()).doesNotContain(SHIFT_TARGET,op.toString());
        }
        req(get(assigned(A,JOINT)),SHIFT_TARGET).andExpect(status().isOk());
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
    }

    @Test void exactManagerReceiptPreservesRecordedFlagAndNeverDiscoversOrMutatesGrants()throws Exception{
        var campus=id(40);var peer=id(41);var op=id(42);
        String target="campus-access-fixture-receipt-target",manager="campus-access-fixture-receipt-manager";
        campus(A,campus,"Synthetic receipt campus");campus(A,peer,"Synthetic receipt peer");
        campus(B,campus,"Synthetic same UUID foreign campus");
        write("insert into school_membership(school_id,subject) values ('%s','%s'),('%s','%s');"
            .formatted(A,target,A,manager)+"insert into membership_role values ('%s','%s','%s'),('%s','%s','%s')"
            .formatted(A,target,ROLE_READ,A,manager,ROLE_MANAGE),A);
        mvc.perform(get(grant(A,campus,op))).andExpect(status().isUnauthorized());
        req(get(grant(A,campus,op)),manager).andExpect(status().isNotFound());
        assertThat(appCount(A,op)).isZero();
        assertThat(audit(A,op,"campus.access.granted")).isZero();
        receipt(req(post(grants(A,campus)),ADMIN,reviewed(A,campus,target,op)).andExpect(status().isCreated()),op,false);
        receipt(req(get(grant(A,campus,op)),manager).andExpect(status().isOk()),op,false);
        req(get(grant(A,campus,op)),target).andExpect(status().isForbidden());
        req(get(grant(A,peer,op)),manager).andExpect(status().isNotFound());
        req(get(grant(B,campus,op)),ADMIN).andExpect(status().isNotFound());
        req(get(grant(A,campus,id(43))),manager).andExpect(status().isNotFound());
        req(get(grants(A,campus)+"/1-1-1-1-1"),manager).andExpect(status().isBadRequest());
        req(get(grants(A,campus)),manager).andExpect(status().isMethodNotAllowed());
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
        assertThat(audit(A,op,"campus.access.revoked")).isZero();

        write(activity(A,target,false),A);
        req(get(assigned(A,campus)),target).andExpect(status().isForbidden());
        receipt(req(get(grant(A,campus,op)),manager).andExpect(status().isOk()),op,false);
        req(put(detail(A,campus)+"/retirement"),ADMIN,"{\"expectedRevision\":0}").andExpect(status().isOk());
        receipt(req(get(grant(A,campus,op)),manager).andExpect(status().isOk()),op,false);

        // Authority may disappear after the first check but before the campus
        // lock wait ends. Only the fresh exact observation can be disclosed.
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()){
            beginScope(blocker,A);
            int pid=pid(blocker);
            try(var p=blocker.prepareStatement("select id from school_campus where school_id=? and id=? for update")){
                p.setObject(1,A);p.setObject(2,campus);p.executeQuery().close();
            }
            var pending=pool.submit(()->req(get(grant(A,campus,op)),manager).andReturn().getResponse());
            try{
                awaitLock(pid,"%school_campus%for share%");
                write("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(A,manager,ROLE_MANAGE),A);
            }finally{blocker.rollback();}
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            var problem=json.readTree(denied.getContentAsByteArray());
            assertThat(problem.isObject()).isTrue();
            // ProblemDetail instance may echo the exact request path, whose grant
            // ID was already supplied by this caller. It must disclose no receipt.
            assertThat(problem.path("instance").asText()).isEqualTo(grant(A,campus,op));
            assertThat(problem.has("id")).isFalse();
            assertThat(problem.has("revoked")).isFalse();
            assertThat(problem.has("subject")).isFalse();
            var withoutInstance=((com.fasterxml.jackson.databind.node.ObjectNode)problem).deepCopy();
            withoutInstance.remove("instance");
            assertThat(withoutInstance.toString()).doesNotContain(target,op.toString());
        }
        req(get(grant(A,campus,op)),manager).andExpect(status().isForbidden());
        assertThat(audit(A,op,"campus.access.revoked")).isZero();
        receipt(req(put(revoke(A,campus,op)),ADMIN).andExpect(status().isOk()),op,true);
        receipt(req(get(grant(A,campus,op)),ADMIN).andExpect(status().isOk()),op,true);
        receipt(req(get(grant(A,campus,op)),ADMIN).andExpect(status().isOk()),op,true);
        try{
            module(A,"campus_access",false);
            req(get(grant(A,campus,op)),ADMIN).andExpect(status().isForbidden());
        }finally{module(A,"campus_access",true);}
        assertThat(appCount(A,op)).isEqualTo(1);
        assertThat(appCount(B,op)).isZero();
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
        assertThat(audit(A,op,"campus.access.revoked")).isEqualTo(1);
        assertThat(number(fixture(),A,"select count(*) from audit_event where school_id=? and resource_id=?",A,op)).isEqualTo(2);
    }

    @Test void exactIssueReceiptBindsReviewedTargetAndGenerationWithoutWritingOrReissuing()throws Exception{
        var campus=id(50);var peer=id(51);var op=id(52);var unused=id(53);
        String target="campus-access-fixture-issue-proof-target",other="campus-access-fixture-issue-proof-other";
        String manager="campus-access-fixture-issue-proof-manager";
        campus(A,campus,"Synthetic issue receipt campus");campus(A,peer,"Synthetic peer issue receipt campus");
        campus(B,campus,"Synthetic same UUID issue receipt campus");
        write("insert into school_membership(school_id,subject) values ('%s','%s'),('%s','%s'),('%s','%s');"
            .formatted(A,target,A,other,A,manager)+"insert into membership_role values ('%s','%s','%s'),('%s','%s','%s'),('%s','%s','%s')"
            .formatted(A,target,ROLE_READ,A,other,ROLE_READ,A,manager,ROLE_MANAGE),A);
        write("insert into school_membership(school_id,subject) values ('%s','%s'); insert into membership_role values ('%s','%s','%s')"
            .formatted(B,target,B,target,ROLE_READ),B);

        String reviewed=reviewed(A,campus,target,op);
        mvc.perform(post(issueReceipt(A,campus)).contentType(MediaType.APPLICATION_JSON).content(reviewed))
            .andExpect(status().isUnauthorized());
        req(post(issueReceipt(A,campus)),target,reviewed).andExpect(status().isForbidden());
        req(post(issueReceipt(A,campus)),manager,issue(manager,op)).andExpect(status().isForbidden());
        req(post(issueReceipt(A,campus)),manager,intent(target,op)).andExpect(status().isBadRequest());
        req(post(issueReceipt(A,campus)),manager,reviewed+" {}").andExpect(status().isBadRequest());
        req(post(issueReceipt(A,campus)),manager,issue(target,op)).andExpect(status().isConflict());
        req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isNotFound());
        assertThat(appCount(A,op)).isZero();
        assertThat(audit(A,op,"campus.access.granted")).isZero();
        receipt(req(post(grants(A,campus)),manager,reviewed).andExpect(status().isCreated()),op,false);
        receipt(req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isOk()),op,false);
        receipt(req(post(issueReceipt(A,campus)),ADMIN,reviewed).andExpect(status().isOk()),op,false);
        req(post(issueReceipt(A,peer)),manager,reviewed).andExpect(status().isConflict());
        req(post(issueReceipt(B,campus)),ADMIN,reviewed).andExpect(status().isConflict());
        req(post(issueReceipt(A,peer)),manager,reviewed(A,peer,target,op)).andExpect(status().isNotFound());
        req(post(issueReceipt(A,campus)),manager,reviewed(A,campus,other,op)).andExpect(status().isConflict());
        req(post(issueReceipt(A,campus)),manager,reviewed(A,campus,target,unused)).andExpect(status().isNotFound());
        assertThat(appCount(A,unused)).isZero();
        assertThat(appCount(B,op)).isZero();

        // Both exact authority checks must be current in the same post-wait
        // observation; a lost target is not a proof of an absent recorded grant.
        denyIssueReceiptAfterCampusWait(campus,manager,reviewed,manager,ROLE_MANAGE,403);
        denyIssueReceiptAfterCampusWait(campus,manager,reviewed,target,ROLE_READ,404);
        receipt(req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isOk()),op,false);
        try{
            module(A,"campus_access",false);
            req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isForbidden());
        }finally{module(A,"campus_access",true);}

        receipt(req(put(revoke(A,campus,op)),manager).andExpect(status().isOk()),op,true);
        receipt(req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isOk()),op,true);
        write(activity(A,target,false),A);
        req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isNotFound());
        receipt(req(get(grant(A,campus,op)),manager).andExpect(status().isOk()),op,true);
        write(activity(A,target,true),A);
        req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isConflict());
        req(post(issueReceipt(A,campus)),manager,reviewed(A,campus,target,op)).andExpect(status().isConflict());
        req(put(detail(A,campus)+"/retirement"),ADMIN,"{\"expectedRevision\":0}").andExpect(status().isOk());
        req(post(issueReceipt(A,campus)),manager,reviewed).andExpect(status().isConflict());
        receipt(req(get(grant(A,campus,op)),manager).andExpect(status().isOk()),op,true);

        assertThat(appCount(A,op)).isEqualTo(1);
        assertThat(appCount(A,unused)).isZero();
        assertThat(appCount(B,op)).isZero();
        assertThat(audit(A,op,"campus.access.granted")).isEqualTo(1);
        assertThat(audit(A,op,"campus.access.revoked")).isEqualTo(1);
        assertThat(number(fixture(),A,"select count(*) from audit_event where school_id=? and resource_id=?",A,op)).isEqualTo(2);
        assertThat(number(fixture(),A,"select count(*) from audit_event where school_id=? and resource_id=?",A,unused)).isZero();
    }

    private void denyIssueReceiptAfterCampusWait(UUID campus,String manager,String reviewed,String actor,UUID role,int expected)throws Exception{
        try(var pool=Executors.newSingleThreadExecutor();var blocker=fixture()){
            beginScope(blocker,A);
            int pid=pid(blocker);
            try(var p=blocker.prepareStatement("select id from school_campus where school_id=? and id=? for update")){
                p.setObject(1,A);p.setObject(2,campus);p.executeQuery().close();
            }
            var pending=pool.submit(()->req(post(issueReceipt(A,campus)),manager,reviewed).andReturn().getResponse());
            boolean removed=false;
            try{
                awaitLock(pid,"%school_campus%for share%");
                write("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(A,actor,role),A);
                removed=true;
                blocker.rollback();
                var denied=pending.get(10,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(expected);
                assertThat(denied.getContentAsString()).doesNotContain(actor,"reviewFingerprint");
            }finally{
                blocker.rollback();
                if(removed)write("insert into membership_role values ('%s','%s','%s')".formatted(A,actor,role),A);
            }
        }
    }

    private static UUID id(int n){return UUID.fromString("d114c05a-072e-4af5-a340-%012d".formatted(n));}
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String assigned(UUID school,UUID campus){return root(school)+"/my-campus-access/"+campus;}
    private static String detail(UUID school,UUID campus){return root(school)+"/campuses/"+campus;}
    private static String grants(UUID school,UUID campus){return detail(school,campus)+"/access-grants";}
    private static String grant(UUID school,UUID campus,UUID grant){return grants(school,campus)+"/"+grant;}
    private static String revoke(UUID school,UUID campus,UUID grant){return grant(school,campus,grant)+"/revocation";}
    private static String review(UUID school,UUID campus){return detail(school,campus)+"/access-grant-review";}
    private static String issueReceipt(UUID school,UUID campus){return detail(school,campus)+"/access-grant-receipt";}
    private static String intent(String subject,UUID op){return "{\"subject\":\""+subject+"\",\"operationId\":\""+op+"\"}";}
    private static String issue(String subject,UUID op){return issue(subject,op,"0".repeat(64));}
    private static String issue(String subject,UUID op,String fingerprint){
        var intent=intent(subject,op);
        return intent.substring(0,intent.length()-1)+",\"reviewFingerprint\":\""+fingerprint+"\"}";
    }
    private String reviewed(UUID school,UUID campus,String subject,UUID op)throws Exception{
        var check=body(req(post(review(school,campus)),ADMIN,intent(subject,op)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(check.size()).isEqualTo(1);
        String fingerprint=check.get("reviewFingerprint").asText();
        assertThat(fingerprint).matches("[0-9a-f]{64}");
        return issue(subject,op,fingerprint);
    }
    private static String activity(UUID school,String actor,boolean active){
        return "update school_membership set active=%s where school_id='%s' and subject='%s'".formatted(active,school,actor);
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsByteArray());}
    private void receipt(ResultActions result,UUID id,boolean revoked)throws Exception{
        var reply=body(result.andExpect(header().string("Cache-Control","no-store")));
        assertThat(reply.size()).isEqualTo(2);
        assertThat(reply.get("id").asText()).isEqualTo(id.toString());
        assertThat(reply.get("revoked").isBoolean()).isTrue();
        assertThat(reply.get("revoked").asBoolean()).isEqualTo(revoked);
    }
    private ResultActions req(MockHttpServletRequestBuilder r,String actor)throws Exception{return req(r,actor,null);}
    private ResultActions req(MockHttpServletRequestBuilder r,String actor,String body)throws Exception{
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(actor))));
    }
    private static void module(UUID school,String module,boolean enabled)throws Exception{
        write("""
            insert into school_module_setting(school_id,module_key,enabled,revision) values ('%s','%s',%s,1)
            on conflict(school_id,module_key) do update set enabled=excluded.enabled,revision=school_module_setting.revision+1
            """.formatted(school,module,enabled),school);
    }
    private static void role(UUID school,UUID role,String label,String permission,String...actors)throws Exception{
        write("insert into school_role(school_id,id,label) values ('%s','%s','%s'); insert into role_permission values ('%s','%s','%s')"
            .formatted(school,role,label,school,role,permission),school);
        for(var actor:actors)write("insert into membership_role values ('%s','%s','%s')".formatted(school,actor,role),school);
    }
    private static void campus(UUID school,UUID campus,String label)throws Exception{
        write("insert into school_campus(school_id,id,code,label) values ('%s','%s','C-%s','%s')"
            .formatted(school,campus,campus.toString().substring(34),label),school);
    }
    private static UUID generation(UUID school,String actor)throws Exception{
        try(var c=fixture();var p=c.prepareStatement("select campus_access_generation from school_membership where school_id=? and subject=?")){
            p.setObject(1,school);p.setString(2,actor);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getObject(1,UUID.class);}
        }
    }
    private static long audit(UUID school,UUID op,String action)throws Exception{
        return number(fixture(),school,"select count(*) from audit_event where school_id=? and resource_id=? and action=? and target_subject is null",school,op,action);
    }
    private static long appCount(UUID school,UUID op)throws Exception{
        return number(app(),school,"select count(*) from school_campus_access_grant where id=?",op);
    }
    private static long number(Connection c,UUID school,String query,Object...args)throws Exception{
        try(c;var p=c.prepareStatement(query)){
            beginScope(c,school);
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }
    private static void beginScope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        if(school!=null)try(var s=c.createStatement()){s.execute("select set_config('eduverse.school_id','"+school+"',true)");}
    }
    private static int pid(Connection c)throws Exception{
        try(var s=c.createStatement();var r=s.executeQuery("select pg_backend_pid()")){r.next();return r.getInt(1);}
    }
    private static void awaitLock(int pid,String like)throws Exception{
        var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
        try(var c=fixture();var p=c.prepareStatement("""
            select exists(select 1 from pg_stat_activity where datname=current_database() and wait_event_type='Lock'
              and query ilike ? and ?=any(pg_blocking_pids(pid)))
            """)){
            p.setString(1,like);p.setInt(2,pid);
            while(System.nanoTime()<until){
                try(var r=p.executeQuery()){if(r.next()&&r.getBoolean(1))return;}
                Thread.sleep(15);
            }
        }
        throw new AssertionError("Expected exact documented fixture lock wait");
    }
    private static void write(String sql,UUID school)throws Exception{
        try(var c=fixture();var s=c.createStatement()){beginScope(c,school);s.execute(sql);c.commit();}
    }
    private static Connection fixture()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static Connection app()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));
    }
}
