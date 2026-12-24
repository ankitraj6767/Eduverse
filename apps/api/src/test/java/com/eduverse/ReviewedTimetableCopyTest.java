package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedTimetableCopyTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedTimetableCopyTest{
    private static final UUID A=id(1),B=id(2),CLASH=id(3),WAIT=id(4),RACE=id(5),COLLISION=id(6),WIDE=id(7),TEACHER_WAIT=id(21),
        YEAR=id(8),CLS=id(9),OTHER_CLS=id(10),SOURCE=id(11),TARGET=id(12),PAST=id(13),
        SUBJECT_ONE=id(14),SUBJECT_TWO=id(15),FIRST=id(16),SECOND=id(17),ROLE=id(18),READ_ROLE=id(19),MANAGE_ROLE=id(20);
    private static final String ADMIN="synthetic-timetable-copy-admin",PEER="synthetic-timetable-copy-peer",TEACHER="synthetic-timetable-copy-teacher-secret",
        READ_ONLY="synthetic-timetable-copy-reader",MANAGE_ONLY="synthetic-timetable-copy-manage-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate fixtureToday;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            LocalDate today=LocalDate.now(ZoneOffset.UTC);
            fixtureToday=today;
            for(UUID school:List.of(A,B,CLASH,WAIT,RACE,COLLISION,WIDE,TEACHER_WAIT)){
                seedSchool(db,school,today);
                seedPeriod(db,school,CLS,SOURCE,FIRST,SUBJECT_ONE,null,1,480,540,"Room A");
                seedPeriod(db,school,CLS,SOURCE,SECOND,SUBJECT_TWO,TEACHER,2,540,600,"Room B");
            }
            // The second copied period conflicts only with this other
            // class in the target term, never its original source term.
            seedPeriod(db,CLASH,OTHER_CLS,TARGET,id(40),SUBJECT_TWO,TEACHER,2,540,600,"Room B");
            for(int i=0;i<49;i++)seedPeriod(db,WIDE,CLS,SOURCE,id(100+i),SUBJECT_ONE,null,3,600+i*10,610+i*10,null);
            db.commit();
        }
    }
    @Test void exactCopyAndLostResponseReplayRemainSeparateFromLaterSourceAndTargetChanges()throws Exception{
        var reviewed=reviewEnvelope(review(A,TARGET,ADMIN).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.alreadyRecorded").value(false)).andExpect(jsonPath("$.sourcePeriods.length()").value(2))
            .andExpect(jsonPath("$.sourcePeriods[0].id").value(FIRST.toString())).andExpect(jsonPath("$.sourcePeriods[1].id").value(SECOND.toString()))
            .andReturn().getResponse());
        assertThat(reviewed.path("source")).isEqualTo(expectedTerm(SOURCE,"Source term",fixtureToday.minusDays(40),fixtureToday.minusDays(10)));
        assertThat(reviewed.path("target")).isEqualTo(expectedTerm(TARGET,"Target term",fixtureToday.plusDays(10),fixtureToday.plusDays(40)));
        assertThat(reviewed.path("sourcePeriods").get(0)).isEqualTo(expectedPeriod(FIRST,SUBJECT_ONE,"SUB1","Synthetic one",1,"08:00","09:00","Room A"));
        assertThat(reviewed.path("sourcePeriods").get(1)).isEqualTo(expectedPeriod(SECOND,SUBJECT_TWO,"SUB2","Synthetic two",2,"09:00","10:00","Room B"));
        assertThat(reviewed.path("alreadyRecorded").booleanValue()).isFalse();
        assertThat(reviewed.path("targetContainsOtherPeriods").booleanValue()).isFalse();

        String input=body(reviewed),fingerprint=reviewed.path("fingerprint").asText();
        UUID firstId=targetId(fingerprint,FIRST),secondId=targetId(fingerprint,SECOND);
        var original=receiptEnvelope(copy(A,TARGET,ADMIN,input).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.recordedPeriods.length()").value(2)).andExpect(jsonPath("$.targetContainsOtherPeriods").value(false))
            .andReturn().getResponse());
        assertThat(List.of(firstId,secondId)).doesNotHaveDuplicates().doesNotContain(FIRST,SECOND);
        var expectedPeriods=json.createArrayNode()
            .add(expectedPeriod(firstId,SUBJECT_ONE,"SUB1","Synthetic one",1,"08:00","09:00","Room A"))
            .add(expectedPeriod(secondId,SUBJECT_TWO,"SUB2","Synthetic two",2,"09:00","10:00","Room B"));
        assertThat(original.path("recordedPeriods")).isEqualTo(expectedPeriods);
        assertThat(original.path("targetContainsOtherPeriods").booleanValue()).isFalse();
        assertThat(receiptEnvelope(copy(A,TARGET,ADMIN,input).andExpect(status().isOk())
            .andReturn().getResponse())).isEqualTo(original);
        var expectedRecorded=reviewed.deepCopy();
        ((com.fasterxml.jackson.databind.node.ObjectNode)expectedRecorded).put("alreadyRecorded",true);
        assertThat(reviewEnvelope(review(A,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(expectedRecorded);
        assertCounts(A,2,2,1);
        assertExactCopiedRows(A,firstId,secondId);
        // Historical replay describes immutable recorded periods, not
        // current teacher eligibility.
        try(var db=owner()){
            execute(db,"update school_membership set active=false where school_id=? and subject=?",A,TEACHER);
            try{
                assertThat(receiptEnvelope(copy(A,TARGET,ADMIN,input).andExpect(status().isOk())
                    .andReturn().getResponse())).isEqualTo(original);
                assertThat(reviewEnvelope(review(A,TARGET,ADMIN).andExpect(status().isOk())
                    .andExpect(jsonPath("$.alreadyRecorded").value(true)).andReturn().getResponse())).isEqualTo(expectedRecorded);
            }finally{execute(db,"update school_membership set active=true where school_id=? and subject=?",A,TEACHER);}
        }
        assertCounts(A,2,2,1);
        // Later independent target and source additions do not turn the
        // original exact copy into a false current whole-term receipt.
        schedule(A,TARGET,ADMIN,4,600,660).andExpect(status().isCreated());
        ((com.fasterxml.jackson.databind.node.ObjectNode)expectedRecorded).put("targetContainsOtherPeriods",true);
        assertThat(reviewEnvelope(review(A,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(expectedRecorded);
        schedule(A,SOURCE,ADMIN,5,600,660).andExpect(status().isCreated());
        var replay=receiptEnvelope(copy(A,TARGET,ADMIN,input).andExpect(status().isOk()).andExpect(jsonPath("$.targetContainsOtherPeriods").value(true))
            .andReturn().getResponse());
        var expectedReplay=original.deepCopy();
        ((com.fasterxml.jackson.databind.node.ObjectNode)expectedReplay).put("targetContainsOtherPeriods",true);
        assertThat(replay).isEqualTo(expectedReplay);
        assertExactCopiedRows(A,firstId,secondId);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and class_id=? and term_id=?",A,CLS,SOURCE)).isEqualTo(3);
            assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and year_id=? and class_id=? and term_id=? and subject_id=? and weekday=4 and starts_minute=600 and ends_minute=660 and teacher_subject is null and room is null",A,YEAR,CLS,TARGET,SUBJECT_ONE)).isOne();
            assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and year_id=? and class_id=? and term_id=? and subject_id=? and weekday=5 and starts_minute=600 and ends_minute=660 and teacher_subject is null and room is null",A,YEAR,CLS,SOURCE,SUBJECT_ONE)).isOne();
        }
        assertCounts(A,3,4,1);
        // A fresh whole-source review cannot overwrite/merge that target.
        review(A,TARGET,ADMIN).andExpect(status().isConflict());
        // Same local UUIDs in another school never share review identity.
        review(B,TARGET,ADMIN).andExpect(status().isForbidden());
        copy(B,TARGET,PEER,input).andExpect(status().isConflict());
        assertCounts(B,0,0,0);
    }
    @Test void strictCurrentAuthoritySelectionBoundsAndEmptyFutureTarget()throws Exception{
        review(A,TARGET,READ_ONLY).andExpect(status().isForbidden());
        review(A,TARGET,MANAGE_ONLY).andExpect(status().isForbidden());
        review(B,PAST,PEER).andExpect(status().isConflict());
        review(WIDE,TARGET,ADMIN).andExpect(status().isUnprocessableEntity());
        var r=json.readTree(review(B,TARGET,PEER).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        String valid=body(r);
        for(String malformed:List.of(valid.replace(FIRST.toString(),SECOND.toString()),
                valid.replace(r.path("fingerprint").asText(),r.path("fingerprint").asText().toUpperCase()),
                valid.replace("\"sourceTermId\"","\"other\""),
                valid.replace("\"sourceTermId\":","\"sourceTermId\":\""+SOURCE+"\",\"sourceTermId\":"),valid+" {}",
                valid.replace(FIRST.toString(),"00000000-0000-0000-0000-000000000000")))
            copy(B,TARGET,PEER,malformed).andExpect(status().isBadRequest());
        mvc.perform(post(path(B,TARGET)).param("unknown","1").with(auth(PEER)).contentType(MediaType.APPLICATION_JSON).content(valid))
            .andExpect(status().isBadRequest());
        mvc.perform(get(path(B,TARGET)).param("sourceTerm",SOURCE.toString(),SOURCE.toString()).with(auth(PEER)))
            .andExpect(status().isBadRequest());
        mvc.perform(post(path(B,TARGET)).queryParam("unknown","1").with(auth(PEER)).contentType(MediaType.APPLICATION_JSON).content(valid))
            .andExpect(status().isBadRequest());
        mvc.perform(post(path(B,TARGET)+"?sourceTerm="+SOURCE).with(auth(PEER)).contentType(MediaType.APPLICATION_JSON).content(valid))
            .andExpect(status().isBadRequest());
        mvc.perform(get(path(B,TARGET)).queryParam("sourceTerm",SOURCE.toString()).queryParam("unknown","1").with(auth(PEER)))
            .andExpect(status().isBadRequest());
        mvc.perform(get(path(B,TARGET)).queryParam("sourceTerm",SOURCE.toString(),SOURCE.toString()).with(auth(PEER)))
            .andExpect(status().isBadRequest());
        var stale=json.createObjectNode().put("sourceTermId",SOURCE.toString()).put("expectedFingerprint","a".repeat(64));
        stale.putArray("periodIds").add(FIRST.toString()).add(SECOND.toString());
        copy(B,TARGET,PEER,json.writeValueAsString(stale)).andExpect(status().isConflict());
        assertCounts(B,0,0,0);
    }
    @Test void secondNativePeriodClashRollsBackFirstInsertAndAllAudits()throws Exception{
        String input=body(json.readTree(review(CLASH,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse().getContentAsString()));
        copy(CLASH,TARGET,ADMIN,input).andExpect(status().isConflict());
        assertCounts(CLASH,0,0,0);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and class_id=? and term_id=?",CLASH,OTHER_CLS,TARGET)).isEqualTo(1);
        }
    }
    @Test void exactDeterministicIdentityCollisionOutsideTargetIsNotReplayOrPartialCreate()throws Exception{
        var review=json.readTree(review(COLLISION,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        UUID conflict=targetId(review.path("fingerprint").asText(),FIRST);
        try(var db=owner()){
            seedPeriod(db,COLLISION,OTHER_CLS,TARGET,conflict,SUBJECT_ONE,null,5,480,540,null);
        }
        copy(COLLISION,TARGET,ADMIN,body(review)).andExpect(status().isConflict());
        assertCounts(COLLISION,0,0,0);
        try(var db=owner()){assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and id=? and class_id=?",COLLISION,conflict,OTHER_CLS)).isEqualTo(1);}
    }
    @Test void twoConcurrentExactCopiesOneAtomicWriteAndOneHistoricalRecovery()throws Exception{
        String input=body(json.readTree(review(RACE,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse().getContentAsString()));
        try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:timetable:"+RACE+":1:class:"+CLS);
            var a=pool.submit(()->copy(RACE,TARGET,ADMIN,input).andReturn().getResponse());
            var b=pool.submit(()->copy(RACE,TARGET,ADMIN,input).andReturn().getResponse());
            try{await(blocker,"timetable_lock");}finally{blocker.rollback();}
            var first=a.get(15,TimeUnit.SECONDS);var second=b.get(15,TimeUnit.SECONDS);
            assertThat(List.of(first.getStatus(),second.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(receiptEnvelope(first)).isEqualTo(receiptEnvelope(second));
        }
        assertCounts(RACE,2,2,1);
    }
    @Test void lateSecondSubjectFkWaitReprovesManagerAndRollsBackBothNativeRows()throws Exception{
        String input=body(json.readTree(review(WAIT,TARGET,ADMIN).andExpect(status().isOk()).andReturn().getResponse().getContentAsString()));
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from academic_subject where school_id=? and year_id=? and id=? for update",WAIT,YEAR,SUBJECT_TWO);
            var pending=pool.submit(()->copy(WAIT,TARGET,ADMIN,input).andReturn().getResponse());
            boolean revoked=false;
            try{
                await(blocker,"insert into class_timetable_period");
                try(var other=owner()){
                    execute(other,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",WAIT,ROLE);
                    revoked=true;
                }
                blocker.rollback();
                assertThat(pending.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
                assertCounts(WAIT,0,0,0);
            }finally{
                blocker.rollback();
                if(revoked)try(var other=owner()){execute(other,"insert into role_permission values (?,?,'academics.manage')",WAIT,ROLE);}
            }
        }
    }
    @Test void lateSecondSubjectFkWaitReprovesTeacherMembershipAndRollsBackBothNativeRows()throws Exception{
        String input=body(json.readTree(review(TEACHER_WAIT,TARGET,ADMIN).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString()));
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"select id from academic_subject where school_id=? and year_id=? and id=? for update",TEACHER_WAIT,YEAR,SUBJECT_TWO);
            var pending=pool.submit(()->copy(TEACHER_WAIT,TARGET,ADMIN,input).andReturn().getResponse());
            boolean deactivated=false;
            try{
                await(blocker,"insert into class_timetable_period");
                try(var other=owner()){
                    execute(other,"update school_membership set active=false where school_id=? and subject=?",TEACHER_WAIT,TEACHER);
                    deactivated=true;
                }
                blocker.rollback();
                assertThat(pending.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(404);
                assertCounts(TEACHER_WAIT,0,0,0);
            }finally{
                blocker.rollback();
                if(deactivated)try(var other=owner()){
                    execute(other,"update school_membership set active=true where school_id=? and subject=?",TEACHER_WAIT,TEACHER);
                }
            }
        }
    }
    private JsonNode expectedTerm(UUID id,String label,LocalDate start,LocalDate end){
        return json.createObjectNode().put("id",id.toString()).put("label",label).put("startsOn",start.toString()).put("endsOn",end.toString());
    }
    private JsonNode expectedPeriod(UUID id,UUID subject,String code,String label,int weekday,String start,String end,String room){
        return json.createObjectNode().put("id",id.toString()).put("subjectId",subject.toString()).put("subjectCode",code)
            .put("subjectLabel",label).put("weekday",weekday).put("startsAt",start).put("endsAt",end).put("room",room);
    }
    private JsonNode reviewEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var value=privateEnvelope(response);
        fields(value,"source","target","sourcePeriods","fingerprint","alreadyRecorded","targetContainsOtherPeriods");
        fields(value.path("source"),"id","label","startsOn","endsOn");
        fields(value.path("target"),"id","label","startsOn","endsOn");
        assertThat(value.path("fingerprint").isTextual()).isTrue();
        assertThat(value.path("fingerprint").asText()).matches("[0-9a-f]{64}");
        assertThat(value.path("alreadyRecorded").isBoolean()).isTrue();
        assertThat(value.path("targetContainsOtherPeriods").isBoolean()).isTrue();
        assertThat(value.path("sourcePeriods").isArray()).isTrue();
        assertThat(value.path("sourcePeriods").size()).isBetween(1,50);
        for(var period:value.path("sourcePeriods"))fields(period,"id","subjectId","subjectCode","subjectLabel","weekday","startsAt","endsAt","room");
        return value;
    }
    private JsonNode receiptEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var value=privateEnvelope(response);
        fields(value,"sourceTermId","targetTermId","recordedPeriods","targetContainsOtherPeriods");
        assertThat(value.path("sourceTermId").asText()).isEqualTo(SOURCE.toString());
        assertThat(value.path("targetTermId").asText()).isEqualTo(TARGET.toString());
        assertThat(value.path("targetContainsOtherPeriods").isBoolean()).isTrue();
        assertThat(value.path("recordedPeriods").isArray()).isTrue();
        assertThat(value.path("recordedPeriods").size()).isBetween(1,50);
        for(var period:value.path("recordedPeriods"))fields(period,"id","subjectId","subjectCode","subjectLabel","weekday","startsAt","endsAt","room");
        return value;
    }
    private static void fields(JsonNode value,String...names){
        assertThat(value.isObject()).isTrue();
        var found=new java.util.HashSet<String>();value.fieldNames().forEachRemaining(found::add);
        assertThat(found).containsExactlyInAnyOrder(names);
    }
    private JsonNode privateEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getHeaders("Content-Type")).hasSize(1);
        assertThat(response.getContentType()).matches("(?i)application/json(?:;\\s*charset=\\s*utf-8)?");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(v->java.util.Arrays.stream(v.split(",",-1)))
            .map(v->v.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate")::contains);
        assertThat(response.getHeaders("Age")).isEmpty();
        assertThat(response.getHeaders("Content-Range")).isEmpty();
        assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();
        assertThat(bytes.length).isBetween(1,128*1024);
        var lengths=response.getHeaders("Content-Length");
        assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty())assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        var value=json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
        assertThat(value.toString()).doesNotContain(TEACHER,"teacherSubject","teacher_subject","roomKey","room_key");
        return value;
    }
    private static void assertExactCopiedRows(UUID school,UUID firstId,UUID secondId)throws Exception{
        try(var db=owner()){
            for(var term:List.of(SOURCE,TARGET)){
                UUID first=term.equals(SOURCE)?FIRST:firstId,second=term.equals(SOURCE)?SECOND:secondId;
                assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and year_id=? and class_id=? and term_id=? and id=? and subject_id=? and weekday=1 and starts_minute=480 and ends_minute=540 and room='Room A' and room_key='room a' and teacher_subject is null",school,YEAR,CLS,term,first,SUBJECT_ONE)).isOne();
                assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and year_id=? and class_id=? and term_id=? and id=? and subject_id=? and weekday=2 and starts_minute=540 and ends_minute=600 and room='Room B' and room_key='room b' and teacher_subject=?",school,YEAR,CLS,term,second,SUBJECT_TWO,TEACHER)).isOne();
            }
            for(var targetId:List.of(firstId,secondId))
                assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='academic.timetable.period-created'",school,ADMIN,targetId,CLS)).isOne();
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and target_resource_id=? and action='academic.timetable.term-copied'",school,ADMIN,TARGET,SOURCE)).isOne();
        }
    }
    private void assertCounts(UUID school,int target,int periodAudits,int copyAudits)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_timetable_period where school_id=? and class_id=? and term_id=?",school,CLS,TARGET)).isEqualTo(target);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action='academic.timetable.period-created'",school)).isEqualTo(periodAudits);
            assertThat(count(db,"select count(*) from audit_event where school_id=? and action='academic.timetable.term-copied'",school)).isEqualTo(copyAudits);
        }
    }
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private ResultActions review(UUID school,UUID target,String actor)throws Exception{
        return mvc.perform(get(path(school,target)).param("sourceTerm",SOURCE.toString()).with(auth(actor)));
    }
    private ResultActions copy(UUID school,UUID target,String actor,String body)throws Exception{
        return mvc.perform(post(path(school,target)).with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private ResultActions schedule(UUID school,UUID term,String actor,int day,int start,int end)throws Exception{
        String body="{\"subjectId\":\""+SUBJECT_ONE+"\",\"weekday\":"+day+",\"startsAt\":\""+clock(start)+"\",\"endsAt\":\""+clock(end)+"\"}";
        return mvc.perform(post(path(school,term).replace("/timetable-copy","/timetable")).with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private String body(JsonNode review)throws Exception{
        var result=json.createObjectNode().put("sourceTermId",review.path("source").path("id").asText())
            .put("expectedFingerprint",review.path("fingerprint").asText());
        var ids=result.putArray("periodIds");
        review.path("sourcePeriods").forEach(period->ids.add(period.path("id").asText()));
        return json.writeValueAsString(result);
    }
    private static String clock(int minute){return "%02d:%02d".formatted(minute/60,minute%60);}
    private static String path(UUID school,UUID term){
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLS+"/terms/"+term+"/timetable-copy";
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void seedSchool(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic copy school','#164E63','UTC','en-IN',false)",school,"synthetic-timetable-copy-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(90),today.plusDays(90));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic other','B')",school,YEAR,CLS,school,YEAR,OTHER_CLS);
        execute(db,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Source term',?,?),(?,?,?,'Target term',?,?),(?,?,?,'Past empty term',?,?)",
            school,YEAR,SOURCE,today.minusDays(40),today.minusDays(10),school,YEAR,TARGET,today.plusDays(10),today.plusDays(40),
            school,YEAR,PAST,today.minusDays(70),today.minusDays(50));
        execute(db,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SUB1','Synthetic one'),(?,?,?,'SUB2','Synthetic two')",
            school,YEAR,SUBJECT_ONE,school,YEAR,SUBJECT_TWO);
        String manager=school.equals(B)?PEER:ADMIN;
        for(String member:List.of(manager,TEACHER,READ_ONLY,MANAGE_ONLY))
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,member);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic manage only')",school,ROLE,school,READ_ROLE,school,MANAGE_ROLE);
        execute(db,"insert into role_permission values (?,?,'academics.read'),(?,?,'academics.manage'),(?,?,'academics.read'),(?,?,'academics.manage')",school,ROLE,school,ROLE,school,READ_ROLE,school,MANAGE_ROLE);
        execute(db,"insert into membership_role values (?,?,?),(?,?,?),(?,?,?)",school,manager,ROLE,school,READ_ONLY,READ_ROLE,school,MANAGE_ONLY,MANAGE_ROLE);
        execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false)",school,YEAR,CLS,TEACHER,school,YEAR,OTHER_CLS,TEACHER);
    }
    private static void seedPeriod(Connection db,UUID school,UUID cls,UUID term,UUID period,UUID subject,String teacher,int day,int start,int end,String room)throws Exception{
        execute(db,"""
            insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,room,room_key,weekday,starts_minute,ends_minute)
            values (?,?,?,?,?,?,?,?,?,?,?,?)
            """,school,YEAR,cls,term,period,subject,teacher,room,room==null?null:room.toLowerCase(java.util.Locale.ROOT),day,start,end);
    }
    private static UUID targetId(String fingerprint,UUID source)throws Exception{
        byte[] digest=MessageDigest.getInstance("SHA-256").digest(("eduverse-timetable-term-copy-id-v1:"+fingerprint+":"+source).getBytes(StandardCharsets.US_ASCII));
        digest[6]=(byte)((digest[6]&0x0f)|0x80);digest[8]=(byte)((digest[8]&0x3f)|0x80);
        var bytes=ByteBuffer.wrap(digest);return new UUID(bytes.getLong(),bytes.getLong());
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a131f001-8f27-4018-8000-%012d".formatted(n));}
}
