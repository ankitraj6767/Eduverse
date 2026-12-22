package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="eduverse.calendar.reviewed-draft-replacement-enabled=true")
@AutoConfigureMockMvc
@Import(ReviewedCalendarDraftReplacementTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedCalendarDraftReplacementTest {
    private static final UUID YEAR=id(1),CLASS=id(2),ORIGINAL=id(3),OTHER=id(4),CLOSURE=id(5),SCHOOL_WIDE=id(6),PRIOR=id(7);
    private static final String MANAGER="synthetic-calendar-draft-manager",PEER="synthetic-calendar-draft-peer",READER="synthetic-calendar-draft-reader",OTHER_MANAGER="synthetic-calendar-draft-other-manager";
    private static final LocalDate OLD_FROM=LocalDate.parse("2098-01-10"),OLD_TO=OLD_FROM.plusDays(1),
        NEW_FROM=LocalDate.parse("2098-02-01"),NEW_TO=NEW_FROM.plusDays(2);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic calendar draft only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String base(){return "/api/v1/schools/"+school+"/calendar-events";}
        String path(){return base()+"/"+ORIGINAL;}
    }
    @Test void exactReplacementRetainsOldAndPeerAndRemainsHistoricalAfterDestinationPublication()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);
        var r=review(f);String wire=input(r);
        assertThat(r.path("schoolId").asText()).isEqualTo(f.school().toString());
        assertThat(r.path("scope").path("yearId").asText()).isEqualTo(YEAR.toString());
        assertThat(r.path("scope").path("classId").asText()).isEqualTo(CLASS.toString());
        assertThat(r.path("scope").path("title").asText()).isEqualTo("Synthetic class event");
        assertThat(r.path("scope").path("kind").asText()).isEqualTo("EVENT");
        assertThat(r.path("source").path("startsOn").asText()).isEqualTo(OLD_FROM.toString());
        req(post(peer.path()+"/reviewed-replacement"),PEER,wire).andExpect(status().isConflict());
        unchanged(peer);
        req(post(f.path()+"/reviewed-replacement"),OTHER_MANAGER,wire).andExpect(status().isConflict());
        receipt(f,OTHER_MANAGER,r).andExpect(status().isNotFound());
        try(var c=db()){exec(c,"update school set timezone='Asia/Kolkata' where id=?",f.school());}
        req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andExpect(status().isConflict());
        try(var c=db()){exec(c,"update school set timezone='UTC' where id=?",f.school());}
        var result=body(req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        UUID dest=UUID.fromString(result.path("replacementId").asText());
        assertThat(dest).isNotEqualTo(ORIGINAL);
        assertThat(result.path("target").path("startsOn").asText()).isEqualTo(NEW_FROM.toString());
        assertThat(result.path("target").path("endsOn").asText()).isEqualTo(NEW_TO.toString());
        assertOriginal(f,"CANCELLED",1);assertOther(f);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and id=? and year_id=? and class_id=? and title='Synthetic class event' and event_kind='EVENT' and starts_on=? and ends_on=? and state='DRAFT' and revision=0",f.school(),dest,YEAR,CLASS,NEW_FROM,NEW_TO)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_event_seat_config where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from school_event_registration_seat where school_id=?",f.school())).isZero();
        }
        assertThat(rows(f)).isEqualTo(3);
        assertThat(body(req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andExpect(status().isOk()))).isEqualTo(result);
        assertThat(body(receipt(f,MANAGER,r).andExpect(status().isOk()))).isEqualTo(result);
        receipt(f,READER,r).andExpect(status().isForbidden());
        req(put(f.base()+"/"+dest+"/state"),MANAGER,"{\"state\":\"PUBLISHED\",\"expectedRevision\":0}").andExpect(status().isOk());
        // Historical recovery never asserts the newer event is still a draft
        // or still lacks independent registration configuration.
        try(var c=db()){
            config(c,f.school(),dest);
            exec(c,"update school set timezone='Asia/Kolkata' where id=?",f.school());
        }
        assertThat(body(receipt(f,MANAGER,r).andExpect(status().isOk()))).isEqualTo(result);
        assertThat(body(req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andExpect(status().isOk()))).isEqualTo(result);
        assertThat(audits(f,"calendar.event.created")).isEqualTo(1);assertThat(audits(f,"calendar.event.cancelled")).isEqualTo(1);
        unchanged(peer);
    }
    @Test void strictScopeAndDatesNeverReplacePublishedClosureSchoolWideOrPreviouslyChangedDraft()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);String proposal=proposal(NEW_FROM,NEW_TO);
        req(post(peer.path()+"/replacement-review"),MANAGER,proposal).andExpect(status().isForbidden());
        req(post(f.path()+"/replacement-review"),READER,proposal).andExpect(status().isForbidden());
        req(post(f.base()+"/"+OTHER+"/replacement-review"),MANAGER,proposal).andExpect(status().isConflict());
        try(var c=db()){
            event(c,f.school(),CLOSURE,CLASS,"CLOSURE","DRAFT",0);
            event(c,f.school(),SCHOOL_WIDE,null,"EVENT","DRAFT",0);
            event(c,f.school(),PRIOR,CLASS,"EVENT","DRAFT",2);
        }
        for(UUID invalid:List.of(CLOSURE,SCHOOL_WIDE,PRIOR))req(post(f.base()+"/"+invalid+"/replacement-review"),MANAGER,proposal).andExpect(status().isConflict());
        req(post(f.path()+"/replacement-review"),MANAGER,proposal(OLD_FROM,OLD_TO)).andExpect(status().isConflict());
        req(post(f.path()+"/replacement-review"),MANAGER,proposal(LocalDate.of(2000,1,1),LocalDate.of(2000,1,2))).andExpect(status().isConflict());
        req(post(f.path()+"/replacement-review"),MANAGER,proposal(LocalDate.of(2099,1,1),LocalDate.of(2099,1,2))).andExpect(status().isBadRequest());
        req(post(f.path()+"/replacement-review"),MANAGER,proposal(NEW_TO,NEW_FROM)).andExpect(status().isBadRequest());
        var r=review(f);String wire=input(r);
        req(post(f.path()+"/reviewed-replacement?unknown=1"),MANAGER,wire).andExpect(status().isBadRequest());
        req(post(f.path()+"/reviewed-replacement"),MANAGER,wire.substring(0,wire.length()-1)+",\"targetStartsOn\":\"2098-02-01\"}").andExpect(status().isBadRequest());
        req(post(f.path()+"/reviewed-replacement"),MANAGER,wire.replace(NEW_FROM.toString(),NEW_FROM.plusDays(1).toString())).andExpect(status().isConflict());
        receipt(f,MANAGER,r).andExpect(status().isNotFound());
        assertOriginal(f,"DRAFT",0);assertOther(f);assertThat(rows(f)).isEqualTo(5);
        assertThat(audits(f,"calendar.event.created")).isZero();assertThat(audits(f,"calendar.event.cancelled")).isZero();
        unchanged(peer);
    }
    @Test void concurrentExactReplacementCommitsOneDraftAndOneHistoricalReplay()throws Exception{
        var f=fixture(MANAGER);String wire=input(review(f));
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:calendar-draft-replacement:"+f.school()+":"+ORIGINAL);
            var one=pool.submit(()->req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andReturn().getResponse().getStatus());
            var two=pool.submit(()->req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andReturn().getResponse().getStatus());
            try{await(blocker,"calendar_replacement_lock");}finally{blocker.rollback();}
            assertThat(List.of(one.get(20,TimeUnit.SECONDS),two.get(20,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertOriginal(f,"CANCELLED",1);assertOther(f);assertThat(rows(f)).isEqualTo(3);
        assertThat(audits(f,"calendar.event.created")).isEqualTo(1);assertThat(audits(f,"calendar.event.cancelled")).isEqualTo(1);
    }
    @Test void actualOriginalRowWaitAndDisabledConfigBlocksReplacementWithoutChangingDraft()throws Exception{
        var f=fixture(MANAGER);String wire=input(review(f));
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select id from school_calendar_event where school_id=? and id=? for update",f.school(),ORIGINAL);
            var pending=pool.submit(()->req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andReturn().getResponse().getStatus());
            try{
                await(blocker,"select id from school_calendar_event");
                // Unsupported synthetic owner configuration deliberately
                // bypasses the native PUBLISHED gate. Even disabled config
                // excludes the source; it is not moved, deleted or enabled.
                config(blocker,f.school(),ORIGINAL);blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(20,TimeUnit.SECONDS)).isEqualTo(409);
        }
        unchanged(f);
        req(post(f.path()+"/replacement-review"),MANAGER,proposal(NEW_FROM,NEW_TO)).andExpect(status().isConflict());
        try(var c=db()){assertThat(count(c,"select count(*) from school_event_seat_config where school_id=? and event_id=? and not enabled and revision=1",f.school(),ORIGINAL)).isEqualTo(1);}
    }
    @Test void actualLateCreationAuditWaitRevocationRollsBackOriginalCancellationAndNewDraft()throws Exception{
        var f=fixture(MANAGER);var r=review(f);String wire=input(r);
        UUID op=UUID.fromString(r.path("operationId").asText()),
            dest=ReviewedCalendarDraftReplacementService.derived("destination",MANAGER,f.school(),ORIGINAL,op),
            marker=ReviewedCalendarDraftReplacementService.derived("creation",MANAGER,f.school(),ORIGINAL,op);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            // Uncommitted marker is invisible to the prior SELECT but
            // forces the later exact audit INSERT to wait on the unique ID.
            exec(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'calendar.event.created',?)",marker,f.school(),MANAGER,dest);
            var pending=pool.submit(()->req(post(f.path()+"/reviewed-replacement"),MANAGER,wire).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.manage'",f.school(),f.role());}
            }finally{blocker.rollback();}
            assertThat(pending.get(20,TimeUnit.SECONDS)).isEqualTo(403);
        }
        unchanged(f);receipt(f,MANAGER,r).andExpect(status().isForbidden());
    }
    @Test void partialMarkerCannotPretendAReplacementOccurred()throws Exception{
        var f=fixture(MANAGER);var r=review(f);
        UUID marker=ReviewedCalendarDraftReplacementService.derived("cancellation",MANAGER,f.school(),ORIGINAL,UUID.fromString(r.path("operationId").asText()));
        try(var c=db()){exec(c,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values (?,?,?,'calendar.event.cancelled',?)",marker,f.school(),MANAGER,ORIGINAL);}
        req(post(f.path()+"/reviewed-replacement"),MANAGER,input(r)).andExpect(status().isConflict());
        receipt(f,MANAGER,r).andExpect(status().isConflict());
        assertOriginal(f,"DRAFT",0);assertOther(f);assertThat(rows(f)).isEqualTo(2);
    }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String proposal(LocalDate from,LocalDate to)throws Exception{return json.writeValueAsString(json.createObjectNode()
        .put("targetStartsOn",from.toString()).put("targetEndsOn",to.toString()));}
    private JsonNode review(Fixture f)throws Exception{
        return body(req(post(f.path()+"/replacement-review"),f.actor(),proposal(NEW_FROM,NEW_TO)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
    }
    private String input(JsonNode r)throws Exception{
        var target=r.path("target");
        return json.writeValueAsString(json.createObjectNode().put("targetStartsOn",target.path("startsOn").asText())
            .put("targetEndsOn",target.path("endsOn").asText()).put("reviewedTimezone",r.path("reviewedTimezone").asText())
            .put("reviewedSchoolDay",r.path("reviewedSchoolDay").asText()).put("expectedFingerprint",r.path("fingerprint").asText()).put("operationId",r.path("operationId").asText()));
    }
    private ResultActions receipt(Fixture f,String actor,JsonNode r)throws Exception{
        var target=r.path("target");return req(get(f.path()+"/replacement-receipt/"+r.path("operationId").asText())
            .param("targetStartsOn",target.path("startsOn").asText()).param("targetEndsOn",target.path("endsOn").asText())
            .param("reviewedTimezone",r.path("reviewedTimezone").asText()).param("reviewedSchoolDay",r.path("reviewedSchoolDay").asText())
            .param("expectedFingerprint",r.path("fingerprint").asText()),actor,null);
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID(),otherRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic calendar draft','#164E63','UTC','en-IN',false)",school,"synthetic-cal-draft-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'calendar',true,1)",school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2098-01-01',date '2098-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,OTHER_MANAGER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic other manager')",school,role,school,readerRole,school,otherRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole,school,OTHER_MANAGER,otherRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'calendar.manage'),(?,?,'calendar.read'),(?,?,'calendar.manage')",school,role,school,readerRole,school,otherRole);
            event(c,school,ORIGINAL,CLASS,"EVENT","DRAFT",0);event(c,school,OTHER,CLASS,"EVENT","PUBLISHED",1);
            c.commit();
        }
        return new Fixture(school,role,manager);
    }
    private static void event(Connection c,UUID school,UUID id,UUID cls,String kind,String state,long revision)throws Exception{
        exec(c,"insert into school_calendar_event(school_id,year_id,class_id,id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?::uuid,?,'Synthetic class event',?,?,?, ?,?)",
            school,YEAR,cls,id,kind,OLD_FROM,OLD_TO,state,revision);
    }
    private static void config(Connection c,UUID school,UUID event)throws Exception{
        exec(c,"insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision) values (?,?,10,date '2098-01-01',date '2098-01-05',false,1)",school,event);
    }
    private static void unchanged(Fixture f)throws Exception{
        assertOriginal(f,"DRAFT",0);assertOther(f);assertThat(rows(f)).isEqualTo(2);
        assertThat(audits(f,"calendar.event.created")).isZero();assertThat(audits(f,"calendar.event.cancelled")).isZero();
    }
    private static void assertOriginal(Fixture f,String state,long revision)throws Exception{
        try(var c=db()){assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and id=? and year_id=? and class_id=? and title='Synthetic class event' and event_kind='EVENT' and starts_on=? and ends_on=? and state=? and revision=?",f.school(),ORIGINAL,YEAR,CLASS,OLD_FROM,OLD_TO,state,revision)).isEqualTo(1);}
    }
    private static void assertOther(Fixture f)throws Exception{
        try(var c=db()){assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and id=? and year_id=? and class_id=? and title='Synthetic class event' and event_kind='EVENT' and starts_on=? and ends_on=? and state='PUBLISHED' and revision=1",f.school(),OTHER,YEAR,CLASS,OLD_FROM,OLD_TO)).isEqualTo(1);}
    }
    private static long rows(Fixture f)throws Exception{try(var c=db()){return count(c,"select count(*) from school_calendar_event where school_id=?",f.school());}}
    private static long audits(Fixture f,String action)throws Exception{try(var c=db()){return count(c,"select count(*) from audit_event where school_id=? and action=?",f.school(),action);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1390000-0000-4000-8000-%012d".formatted(n));}
}

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedCalendarDraftReplacementTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedCalendarDraftReplacementDefaultOffTest {
    @Autowired MockMvc mvc;
    @Test void reviewedRoutesDefaultOff()throws Exception{
        String path="/api/v1/schools/a1390000-0000-4000-8000-000000000901/calendar-events/a1390000-0000-4000-8000-000000000902";
        String actor="synthetic-calendar-disabled",op="a1390000-0000-4000-8000-000000000903",fp="a".repeat(64);
        mvc.perform(post(path+"/replacement-review").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetStartsOn\":\"2098-02-01\",\"targetEndsOn\":\"2098-02-03\"}")).andExpect(status().isNotFound());
        mvc.perform(post(path+"/reviewed-replacement").with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetStartsOn\":\"2098-02-01\",\"targetEndsOn\":\"2098-02-03\",\"reviewedTimezone\":\"UTC\",\"reviewedSchoolDay\":\"2098-01-01\",\"expectedFingerprint\":\""+fp+"\",\"operationId\":\""+op+"\"}")).andExpect(status().isNotFound());
        mvc.perform(get(path+"/replacement-receipt/"+op).with(jwt().jwt(j->j.subject(actor)))
            .param("targetStartsOn","2098-02-01").param("targetEndsOn","2098-02-03")
            .param("reviewedTimezone","UTC").param("reviewedSchoolDay","2098-01-01").param("expectedFingerprint",fp)).andExpect(status().isNotFound());
    }
}
