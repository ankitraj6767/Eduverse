package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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

@SpringBootTest(properties={"eduverse.withdrawal.exam-first-mark-guard-enabled=false","eduverse.withdrawal.cross-domain-gates-approved=false"})
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ExamMarkWriterAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ExamMarkWriterAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),TERM=id(3),SUBJECT=id(4),EXAM=id(5),STUDENT=id(6),SETUP_EXAM=id(7);
    static final String MANAGER="synthetic-mark-write-manager",ENTER="synthetic-mark-write-enter",
        APPROVER="synthetic-mark-write-approver",PUBLISHER="synthetic-mark-write-publisher",PEER="synthetic-mark-write-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic mark writer identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID enterRole,UUID approveRole,UUID publishRole,String manager){
        String root(UUID exam){return "/api/v1/schools/"+school+"/exam-sessions/"+exam;}
        String mark(){return root(EXAM)+"/students/"+STUDENT+"/mark";}
    }
    enum Command {SETUP,FIRST,REVISION,APPROVE,RELEASE,WITHDRAW}

    @Test void exactOrdinaryCommandsRollBackAfterActualAuditWaitAndActionRoleOrMemberLoss()throws Exception{
        var peer=fixture(PEER);record(peer,ENTER,0,71).andExpect(status().isOk());var peerBefore=stored(peer);
        for(Command command:Command.values()){
            var f=fixture(MANAGER);prepare(f,command);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var task=pool.submit(()->execute(f,command).andReturn().getResponse());
                try{
                    awaitBlocked(observer,pid,"%insert into audit_event%",task);
                    try(var c=db()){
                        switch(command){
                            case SETUP -> revoke(c,f,f.managerRole(),"exams.manage");
                            case FIRST,REVISION -> revoke(c,f,f.enterRole(),"exams.marks.enter");
                            case APPROVE -> revoke(c,f,f.approveRole(),"exams.marks.approve");
                            case RELEASE -> revoke(c,f,f.publishRole(),"exams.marks.publish");
                            case WITHDRAW -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),PUBLISHER);
                        }
                    }
                }finally{blocker.rollback();}
                assertDenied(task.get(30,TimeUnit.SECONDS),command==Command.SETUP?f.root(SETUP_EXAM)+"/mark-policy":
                    command==Command.FIRST||command==Command.REVISION?f.mark():f.mark()+"/state",403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualMarkRowWaitRejectsLostActionAndCurrentAssignedFallbackAfterBroadLoss()throws Exception{
        for(boolean loseAction:List.of(true,false)){
            var f=fixture(MANAGER);record(f,ENTER,0,71).andExpect(status().isOk());var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                assertThat(count(blocker,"select 1 from exam_mark where school_id=? and exam_id=? and student_id=? for update",f.school(),EXAM,STUDENT)).isEqualTo(1);
                var task=pool.submit(()->(loseAction?change(f,APPROVER,"APPROVE",1,1):record(f,MANAGER,1,74)).andReturn().getResponse());
                try{
                    awaitBlocked(observer,pid,"%for update of m%",task);
                    try(var c=db()){
                        if(loseAction)revoke(c,f,f.approveRole(),"exams.marks.approve");
                        else{
                            c.setAutoCommit(false);
                            exec(c,"set local lock_timeout='5s'");
                            exec(c,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                            revoke(c,f,f.managerRole(),"exams.manage");
                            exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,MANAGER);
                            c.commit();
                        }
                    }
                }finally{blocker.rollback();}
                assertDenied(task.get(30,TimeUnit.SECONDS),loseAction?f.mark()+"/state":f.mark(),loseAction?403:404);
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void ordinaryMarkHistoryRevisionReleaseAndHistoricalWithdrawalRulesRemainExact()throws Exception{
        var f=fixture(MANAGER);
        setup(f).andExpect(status().isCreated()).andExpect(jsonPath("$.maximumPoints").value(100));
        setup(f).andExpect(status().isConflict());
        record(f,ENTER,0,101).andExpect(status().isBadRequest());
        record(f,ENTER,0,71).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.points").value(71));
        record(f,ENTER,0,72).andExpect(status().isConflict());
        change(f,APPROVER,"APPROVE",1,1).andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(1));
        change(f,PUBLISHER,"RELEASE",2,1).andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(1));
        record(f,ENTER,3,74).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(4))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.releasedVersion").value(1));
        change(f,APPROVER,"APPROVE",4,2).andExpect(status().isOk()).andExpect(jsonPath("$.approvedVersion").value(2));
        change(f,PUBLISHER,"RELEASE",5,2).andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(2));
        // Withdrawing an older delivery retains the currently released one.
        change(f,PUBLISHER,"WITHDRAW",6,1).andExpect(status().isOk()).andExpect(jsonPath("$.releasedVersion").value(2));
        try(var c=db()){exec(c,"update exam_session set state='CANCELLED',revision=revision+1 where school_id=? and id=?",f.school(),EXAM);}
        // Native historical withdrawal is still valid after cancellation;
        // no added placement/participation decision is made here.
        change(f,PUBLISHER,"WITHDRAW",7,2).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(8))
            .andExpect(jsonPath("$.releasedVersion").value(org.hamcrest.Matchers.nullValue()));
        var finalRows=stored(f);
        change(f,PUBLISHER,"WITHDRAW",8,2).andExpect(status().isConflict());
        change(f,PUBLISHER,"RELEASE",8,2).andExpect(status().isConflict());
        record(f,ENTER,8,75).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(finalRows);
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=?",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from exam_mark_delivery where school_id=? and exam_id=? and student_id=? and withdrawn_at is not null",f.school(),EXAM,STUDENT)).isEqualTo(2);
        }
    }

    @Test void existingRecordedMarkCorrectionReturnsExactPrivateNativeReceiptAndReadback()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        record(peer,ENTER,0,71).andExpect(status().isOk());var peerBefore=stored(peer);
        record(f,ENTER,0,71).andExpect(status().isOk());
        change(f,APPROVER,"APPROVE",1,1).andExpect(status().isOk());
        change(f,PUBLISHER,"RELEASE",2,1).andExpect(status().isOk());
        var prior=mvc.perform(get(f.mark()).with(auth(ENTER))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(3))
            .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.approvedVersion").value(1))
            .andExpect(jsonPath("$.releasedVersion").value(1)).andExpect(jsonPath("$.points").value(71))
            .andReturn().getResponse();
        JsonNode original=privateMarkEnvelope(prior);
        var response=record(f,ENTER,3,74).andExpect(status().isOk())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")))
            .andExpect(header().doesNotExist("Content-Range")).andExpect(header().doesNotExist("Age"))
            .andExpect(header().doesNotExist("Content-Encoding"))
            .andExpect(jsonPath("$.revision").value(4)).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.approvedVersion").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.releasedVersion").value(1)).andExpect(jsonPath("$.status").value("SCORED"))
            .andExpect(jsonPath("$.points").value(74)).andExpect(jsonPath("$.maximumPoints").value(100))
            .andExpect(jsonPath("$.gradeLabel").value(org.hamcrest.Matchers.nullValue())).andReturn().getResponse();
        var correction=privateMarkEnvelope(response);
        var fields=new java.util.HashSet<String>();correction.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("revision","version","approvedVersion","releasedVersion","status","points","maximumPoints","gradeLabel");
        assertThat(correction.path("releasedVersion")).isEqualTo(original.path("releasedVersion"));
        assertThat(correction.path("maximumPoints")).isEqualTo(original.path("maximumPoints"));
        var readback=mvc.perform(get(f.mark()).with(auth(ENTER))).andExpect(status().isOk())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().doesNotExist("Content-Range")).andReturn().getResponse();
        assertThat(privateMarkEnvelope(readback)).isEqualTo(correction);
        var corrected=stored(f);
        record(f,ENTER,3,74).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(corrected);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=?",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=? and version=1 and points=71",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=? and version=2 and points=74",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from exam_mark_delivery where school_id=? and exam_id=? and student_id=? and mark_version=1 and withdrawn_at is null",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action='exams.marks.recorded'",f.school(),EXAM,STUDENT)).isEqualTo(2);
        }
    }

    @Test void existingMarkApprovalReturnsExactPrivateNativeReceiptAndReadback()throws Exception{
        var f=fixture(MANAGER,true);var peer=fixture(PEER);
        record(peer,ENTER,0,71).andExpect(status().isOk());var peerBefore=stored(peer);
        record(f,ENTER,0,71).andExpect(status().isOk());
        change(f,APPROVER,"APPROVE",1,1).andExpect(status().isOk());
        change(f,PUBLISHER,"RELEASE",2,1).andExpect(status().isOk());
        record(f,ENTER,3,74).andExpect(status().isOk());
        var prior=mvc.perform(get(f.mark()).with(auth(APPROVER))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(4))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.approvedVersion").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.releasedVersion").value(1)).andExpect(jsonPath("$.points").value(74))
            .andExpect(jsonPath("$.maximumPoints").value(100)).andExpect(jsonPath("$.gradeLabel").value("SYN-A"))
            .andReturn().getResponse();
        var original=privateMarkEnvelope(prior);var before=stored(f);
        var response=change(f,APPROVER,"APPROVE",4,2).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(5)).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.approvedVersion").value(2)).andExpect(jsonPath("$.releasedVersion").value(1))
            .andExpect(jsonPath("$.status").value("SCORED")).andExpect(jsonPath("$.points").value(74))
            .andExpect(jsonPath("$.maximumPoints").value(100)).andExpect(jsonPath("$.gradeLabel").value("SYN-A"))
            .andReturn().getResponse();
        var approval=privateMarkEnvelope(response);
        var fields=new java.util.HashSet<String>();approval.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("revision","version","approvedVersion","releasedVersion","status","points","maximumPoints","gradeLabel");
        for(String field:List.of("version","releasedVersion","status","points","maximumPoints","gradeLabel"))
            assertThat(approval.path(field)).isEqualTo(original.path(field));
        var readback=mvc.perform(get(f.mark()).with(auth(APPROVER))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        assertThat(privateMarkEnvelope(readback)).isEqualTo(approval);
        var approved=stored(f);
        // Only the original mark's approval pointer/revision and one audit
        // may change, never a version, delivery, placement or policy row.
        for(int index:List.of(0,1,3,4,5))assertThat(approved.get(index)).isEqualTo(before.get(index));
        assertThat(approved.get(2)).isNotEqualTo(before.get(2));
        assertThat(approved.get(6)).isNotEqualTo(before.get(6));
        change(f,APPROVER,"APPROVE",4,2).andExpect(status().isConflict());
        change(f,APPROVER,"APPROVE",5,2).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(approved);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_mark where school_id=? and exam_id=? and student_id=? and revision=5 and current_version=2 and approved_version=2 and released_version=1",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=?",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from exam_mark_delivery where school_id=? and exam_id=? and student_id=? and withdrawn_at is null",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action='exams.marks.approve'",f.school(),EXAM,STUDENT)).isEqualTo(2);
        }
    }

    @Test void existingMarkReleaseReturnsExactPrivateNativeReceiptAndReadback()throws Exception{
        var f=fixture(MANAGER,true);var peer=fixture(PEER,true);
        record(peer,ENTER,0,71).andExpect(status().isOk());var peerBefore=stored(peer);
        record(f,ENTER,0,71).andExpect(status().isOk());
        change(f,APPROVER,"APPROVE",1,1).andExpect(status().isOk());
        change(f,PUBLISHER,"RELEASE",2,1).andExpect(status().isOk());
        record(f,ENTER,3,74).andExpect(status().isOk());
        change(f,APPROVER,"APPROVE",4,2).andExpect(status().isOk());
        var prior=mvc.perform(get(f.mark()).with(auth(PUBLISHER))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(5))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.approvedVersion").value(2))
            .andExpect(jsonPath("$.releasedVersion").value(1)).andExpect(jsonPath("$.status").value("SCORED"))
            .andExpect(jsonPath("$.points").value(74)).andExpect(jsonPath("$.maximumPoints").value(100))
            .andExpect(jsonPath("$.gradeLabel").value("SYN-A")).andReturn().getResponse();
        var original=privateMarkEnvelope(prior);var before=stored(f);var historical=firstDeliveryFingerprint(f);
        change(f,APPROVER,"RELEASE",5,2).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);
        var response=change(f,PUBLISHER,"RELEASE",5,2).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(6)).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.approvedVersion").value(2)).andExpect(jsonPath("$.releasedVersion").value(2))
            .andExpect(jsonPath("$.status").value("SCORED")).andExpect(jsonPath("$.points").value(74))
            .andExpect(jsonPath("$.maximumPoints").value(100)).andExpect(jsonPath("$.gradeLabel").value("SYN-A"))
            .andReturn().getResponse();
        var released=privateMarkEnvelope(response);
        var fields=new java.util.HashSet<String>();released.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("revision","version","approvedVersion","releasedVersion","status","points","maximumPoints","gradeLabel");
        for(String field:List.of("version","approvedVersion","status","points","maximumPoints","gradeLabel"))
            assertThat(released.path(field)).isEqualTo(original.path(field));
        var readback=mvc.perform(get(f.mark()).with(auth(PUBLISHER))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        assertThat(privateMarkEnvelope(readback)).isEqualTo(released);
        var after=stored(f);
        // Release changes the review revision/released pointer, appends exact
        // delivery metadata and audit, but does not rewrite any saved mark.
        for(int index:List.of(0,1,3,5))assertThat(after.get(index)).isEqualTo(before.get(index));
        for(int index:List.of(2,4,6))assertThat(after.get(index)).isNotEqualTo(before.get(index));
        assertThat(firstDeliveryFingerprint(f)).isEqualTo(historical);
        change(f,PUBLISHER,"RELEASE",5,2).andExpect(status().isConflict());
        change(f,PUBLISHER,"RELEASE",6,2).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(after);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_mark where school_id=? and exam_id=? and student_id=? and revision=6 and current_version=2 and approved_version=2 and released_version=2",f.school(),EXAM,STUDENT)).isOne();
            assertThat(count(c,"select count(*) from exam_mark_version where school_id=? and exam_id=? and student_id=?",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from exam_mark_delivery where school_id=? and exam_id=? and student_id=? and mark_version in (1,2) and withdrawn_at is null",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and actor_subject=? and action='exams.marks.release'",f.school(),EXAM,STUDENT,PUBLISHER)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action='exams.marks.approve'",f.school(),EXAM,STUDENT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and action='exams.marks.recorded'",f.school(),EXAM,STUDENT)).isEqualTo(2);
        }
    }

    private static String firstDeliveryFingerprint(Fixture f)throws Exception{
        try(var c=db();var p=c.prepareStatement("select md5(to_jsonb(d)::text) from exam_mark_delivery d where school_id=? and exam_id=? and student_id=? and mark_version=1")){
            p.setObject(1,f.school());p.setObject(2,EXAM);p.setObject(3,STUDENT);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();String fingerprint=r.getString(1);assertThat(r.next()).isFalse();return fingerprint;}
        }
    }

    // Match the mobile bounded private JSON envelope without assuming a
    // particular directive order or forcing a Content-Length header.
    private JsonNode privateMarkEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var media=response.getHeaders("Content-Type");
        assertThat(media).hasSize(1);
        assertThat(media.getFirst().trim()).matches("(?i)application/json(?:[ \\t]*;[ \\t]*charset[ \\t]*=[ \\t]*(?:utf-8|\\\"utf-8\\\"))?");
        var allowed=java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(value->java.util.Arrays.stream(value.split(",",-1)))
            .map(value->value.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(allowed::contains);
        assertThat(response.getHeaders("Age")).isEmpty();
        assertThat(response.getHeaders("Content-Range")).isEmpty();
        assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();
        assertThat(bytes.length).isBetween(1,4096);
        var lengths=response.getHeaders("Content-Length");
        assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty()){
            assertThat(lengths.getFirst().trim()).matches("0|[1-9][0-9]{0,7}");
            assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        }
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
    }

    private void prepare(Fixture f,Command c)throws Exception{
        if(c==Command.SETUP||c==Command.FIRST)return;
        record(f,ENTER,0,71).andExpect(status().isOk());
        if(c==Command.APPROVE)return;
        change(f,APPROVER,"APPROVE",1,1).andExpect(status().isOk());
        if(c==Command.RELEASE)return;
        change(f,PUBLISHER,"RELEASE",2,1).andExpect(status().isOk());
    }
    private ResultActions execute(Fixture f,Command c)throws Exception{
        return switch(c){
            case SETUP -> setup(f);
            case FIRST -> record(f,ENTER,0,71);
            case REVISION -> record(f,ENTER,3,74);
            case APPROVE -> change(f,APPROVER,"APPROVE",1,1);
            case RELEASE -> change(f,PUBLISHER,"RELEASE",2,1);
            case WITHDRAW -> change(f,PUBLISHER,"WITHDRAW",3,1);
        };
    }
    private ResultActions setup(Fixture f)throws Exception{
        return mvc.perform(post(f.root(SETUP_EXAM)+"/mark-policy").with(auth(f.manager())).contentType(MediaType.APPLICATION_JSON)
            .content("{\"maximumPoints\":100}"));
    }
    private ResultActions record(Fixture f,String actor,long revision,int points)throws Exception{
        return mvc.perform(put(f.mark()).with(auth(actor)).contentType(MediaType.APPLICATION_JSON)
            .content("{\"status\":\"SCORED\",\"points\":"+points+",\"expectedRevision\":"+revision+"}"));
    }
    private ResultActions change(Fixture f,String actor,String action,long revision,long version)throws Exception{
        return mvc.perform(put(f.mark()+"/state").with(auth(actor)).contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\""+action+"\",\"expectedRevision\":"+revision+",\"version\":"+version+"}"));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}

    private void assertDenied(org.springframework.mock.web.MockHttpServletResponse response,String path,int status)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);assertThat(response.getHeader("Cache-Control")).contains("no-store");
        String raw=response.getContentAsString();
        if(!raw.isBlank()){
            var denied=json.readTree(raw);assertThat(denied.isObject()).isTrue();
            if(denied.has("instance")){
                assertThat(denied.path("instance").asText()).isEqualTo(path);
                ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
            }
            assertThat(denied.toString()).doesNotContain("maximumPoints","points","gradeLabel","SCORED","approvedVersion","releasedVersion",STUDENT.toString());
        }
    }
    private static void awaitBlocked(Connection observer,long blocker,String query,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,query)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected exact mark writer wait: "+query);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{return fixture(manager,false);}
    private static Fixture fixture(String manager,boolean withScale)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic mark writer','#164E63','UTC','en-IN',false)",school,"synth-mark-writer-"+school);
            UUID mr=grant(c,school,manager,"exams.manage","exams.marks.enter");
            UUID er=grant(c,school,ENTER,"exams.marks.enter");
            UUID ar=grant(c,school,APPROVER,"exams.marks.approve");
            UUID pr=grant(c,school,PUBLISHER,"exams.marks.publish");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            for(String actor:List.of(manager,ENTER,APPROVER,PUBLISHER))
                exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-EXAM','Synthetic fictional learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            exec(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic exam',date '2032-06-01',540,600,'PUBLISHED',1),(?,?,?,?,?,?,'Synthetic setup exam',date '2032-06-02',540,600,'DRAFT',0)",school,YEAR,TERM,CLASS,SUBJECT,EXAM,school,YEAR,TERM,CLASS,SUBJECT,SETUP_EXAM);
            if(withScale){
                UUID scale=id(8);
                exec(c,"insert into exam_grading_scale(school_id,id,scale_key,label,version) values (?,?,'syn-a','Synthetic scale',1)",school,scale);
                exec(c,"insert into exam_grading_band(school_id,scale_id,minimum_percent,grade_label) values (?,?,0,'SYN-B'),(?,?,70,'SYN-A')",school,scale,school,scale);
                exec(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points,grading_scale_id) values (?,?,100,?)",school,EXAM,scale);
            }else{
                exec(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,EXAM);
            }
            c.commit();return new Fixture(school,mr,er,ar,pr,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static void revoke(Connection c,Fixture f,UUID role,String permission)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),role,permission);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("exam_session","exam_mark_policy","exam_mark","exam_mark_version","exam_mark_delivery","student_placement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1630000-0000-4000-8000-%012d".formatted(n));}
}
