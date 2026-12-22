package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StaffLeaveReviewLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffLeaveReviewLateAuthorityTest {
    private static final UUID CATEGORY=id(1),LEAVE=id(2);
    private static final String REVIEWER="synthetic-leave-exact-reviewer",STAFF="synthetic-leave-exact-staff",PEER="synthetic-leave-exact-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic leave review only");};}}
    record Fixture(UUID school,UUID role,String reviewer){
        String root(){return "/api/v1/schools/"+school+"/staff-leave/review";}
        String path(){return root()+"/"+LEAVE;}
    }

    @Test void actualLateAuditWaitThenGrantOrMembershipLossRollsBackExactReviewerDecision()throws Exception{
        for(boolean membershipLoss:List.of(false,true)){
            var f=fixture(REVIEWER);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->decide(f,REVIEWER,membershipLoss?"REJECT":"APPROVE",0).andReturn().getResponse().getStatus());
                try{
                    await(blocker,"insert into audit_event");
                    revoke(f,membershipLoss);
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            unchanged(f);
            read(f,REVIEWER).andExpect(status().isForbidden());
            queue(f,REVIEWER).andExpect(status().isForbidden());
            mvc.perform(get("/api/v1/schools/"+f.school()+"/my-staff-leave/requests/"+LEAVE).with(jwt().jwt(j->j.subject(STAFF))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.revision").value(0));
        }
    }
    @Test void actualBlockedPrivateQueueAndExactReadRecheckReviewerBeforeReturningData()throws Exception{
        for(boolean exact:List.of(false,true)){
            var f=fixture(REVIEWER);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table school_staff_leave in access exclusive mode");
                var pending=pool.submit(()->(exact?read(f,REVIEWER):queue(f,REVIEWER)).andReturn().getResponse());
                try{
                    await(blocker,"from school_staff_leave");
                    revoke(f,false);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                var problem=json.readTree(response.getContentAsString());
                assertThat(problem.isObject()).isTrue();
                // Spring's generic ProblemDetail repeats only the request URI
                // in instance. Verify that exact supplied path before excluding
                // it from the private payload assertion; do not strip any other field.
                assertThat(problem.path("instance").asText()).isEqualTo(exact?f.path():f.root());
                assertThat(problem.path("status").asInt()).isEqualTo(403);
                ((com.fasterxml.jackson.databind.node.ObjectNode)problem).remove("instance");
                assertThat(problem.toString()).doesNotContain("Synthetic Educator","General leave","Synthetic request",
                    LEAVE.toString(),STAFF,REVIEWER,"reason","staffSubject","reviewerSubject");
            }
            unchanged(f);
        }
    }
    @Test void independentCurrentReviewerRetainsLegacyPendingOtherStaffSnapshotEvenIfApplicantInactive()throws Exception{
        var f=fixture(REVIEWER);var peer=fixture(PEER);
        read(peer,REVIEWER).andExpect(status().isForbidden());
        read(f,STAFF).andExpect(status().isNotFound()); // self is not reviewer-visible
        decide(f,STAFF,"APPROVE",0).andExpect(status().isForbidden());
        try(var c=db()){exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),STAFF);}
        var record=json.readTree(read(f,REVIEWER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(LEAVE.toString())).andExpect(jsonPath("$.staffLabel").value("Synthetic Educator"))
            .andExpect(jsonPath("$.categoryLabel").value("General leave")).andExpect(jsonPath("$.state").value("PENDING"))
            .andReturn().getResponse().getContentAsString());
        assertThat(record.size()).isEqualTo(8);
        assertThat(record.toString()).doesNotContain(REVIEWER,STAFF,"reviewerSubject","staffSubject","reason","title","email","operationId");
        queue(f,REVIEWER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        decide(f,REVIEWER,"APPROVE",0).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("APPROVED")).andExpect(jsonPath("$.revision").value(1));
        decide(f,REVIEWER,"REJECT",1).andExpect(status().isConflict());
        queue(f,REVIEWER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_staff_leave where school_id=? and id=? and staff_subject=? and reviewer_subject=? and reviewed_at is not null and state='APPROVED' and revision=1",
                f.school(),LEAVE,STAFF,REVIEWER)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='leave.request.approved'",f.school(),LEAVE)).isEqualTo(1);
        }
        unchanged(peer);
    }

    private ResultActions read(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions queue(Fixture f,String actor)throws Exception{return mvc.perform(get(f.root()).param("limit","1").with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions decide(Fixture f,String actor,String decision,long revision)throws Exception{
        return mvc.perform(put(f.path()+"/decision").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"decision\":\""+decision+"\",\"expectedRevision\":"+revision+"}"));
    }
    private static Fixture fixture(String reviewer)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),staffRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic leave review','#164E63','UTC','en-IN',false)",school,"synthetic-leave-review-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'leave',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,reviewer,school,STAFF);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reviewer'),(?,?,'Synthetic staff')",school,role,school,staffRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,reviewer,role,school,STAFF,staffRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'leave.review'),(?,?,'leave.request'),(?,?,'leave.review')",school,role,school,staffRole,school,staffRole);
            exec(c,"insert into school_leave_category(school_id,id,code,label) values (?,?,'GENERAL','General leave')",school,CATEGORY);
            exec(c,"insert into school_staff_leave(school_id,id,staff_subject,staff_label,operation_id,category_id,category_label,starts_on,ends_on,title) values (?,?,?,'Synthetic Educator',?,?,'General leave',date '2098-02-01',date '2098-02-02','Synthetic request')",
                school,LEAVE,STAFF,UUID.randomUUID(),CATEGORY);
            c.commit();
        }
        return new Fixture(school,role,reviewer);
    }
    private static void revoke(Fixture f,boolean membershipLoss)throws Exception{
        try(var c=db()){
            if(membershipLoss)exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.reviewer());
            else exec(c,"delete from role_permission where school_id=? and role_id=? and permission='leave.review'",f.school(),f.role());
        }
    }
    private static void unchanged(Fixture f)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_staff_leave where school_id=? and id=? and staff_subject=? and staff_label='Synthetic Educator' and category_id=? and category_label='General leave' and starts_on=date '2098-02-01' and ends_on=date '2098-02-02' and title='Synthetic request' and state='PENDING' and revision=0 and reviewer_subject is null and reviewed_at is null",
                f.school(),LEAVE,STAFF,CATEGORY)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action in ('leave.request.approved','leave.request.rejected')",f.school(),LEAVE)).isZero();
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1410000-0000-4000-8000-%012d".formatted(n));}
}
