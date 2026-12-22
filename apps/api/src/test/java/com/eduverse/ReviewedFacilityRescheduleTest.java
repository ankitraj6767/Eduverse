package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReviewedFacilityRescheduleTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReviewedFacilityRescheduleTest{
    private static final UUID A=id(1),B=id(2),STALE=id(3),COLLISION=id(4),PARTIAL=id(5),RACE=id(6),WAIT=id(7),LATE=id(8),
        CATEGORY=id(9),ROOM=id(10),OTHER_ROOM=id(11),ORIGINAL=id(12),OTHER_BOOKING=id(13),OP=id(14),BOOK_ROLE=id(15),
        PEER_ROLE=id(16),MANAGE_ROLE=id(17),READ_ROLE=id(18);
    private static final String OWNER="synthetic-facility-move-owner",PEER="synthetic-facility-move-peer",
        MANAGER="synthetic-facility-move-manager",READER="synthetic-facility-move-reader";
    private static final String ZONE="Asia/Kolkata",MOVE_ACTION="facility.reservation.rescheduled";
    private LocalDate today;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @BeforeAll void seed()throws Exception{
        today=LocalDate.now(ZoneId.of(ZONE));
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:List.of(A,B,STALE,COLLISION,PARTIAL,RACE,WAIT,LATE)){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic facility reschedule','#164E63',?,'en-IN',false)",school,"synthetic-facility-move-"+school.toString().substring(34),ZONE);
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'facilities',true,1)",school);
                for(String actor:List.of(OWNER,PEER,MANAGER,READER))
                    execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
                for(UUID role:List.of(BOOK_ROLE,PEER_ROLE,MANAGE_ROLE,READ_ROLE))
                    execute(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic role "+role.toString().substring(34));
                execute(db,"insert into membership_role values (?,?,?),(?,?,?),(?,?,?),(?,?,?)",school,OWNER,BOOK_ROLE,school,PEER,PEER_ROLE,school,MANAGER,MANAGE_ROLE,school,READER,READ_ROLE);
                execute(db,"insert into role_permission values (?,?,'facilities.reservations.book'),(?,?,'facilities.reservations.book'),(?,?,'facilities.reservations.manage'),(?,?,'facilities.reservations.read')",
                    school,BOOK_ROLE,school,PEER_ROLE,school,MANAGE_ROLE,school,READ_ROLE);
                execute(db,"insert into school_facility_category(school_id,id,code,label) values (?,?,'SYN','Synthetic category')",school,CATEGORY);
                execute(db,"insert into school_facility(school_id,category_id,id,code,label,capacity) values (?,?,?,'ROOM','Synthetic room',30),(?,?,?,'OTHER','Synthetic other',15)",
                    school,CATEGORY,ROOM,school,CATEGORY,OTHER_ROOM);
                booking(db,school,ROOM,ORIGINAL,OP,school.equals(B)?PEER:OWNER,at(1,9,0),at(1,9,30));
                booking(db,school,ROOM,OTHER_BOOKING,id(19),PEER,at(1,11,0),at(1,11,30));
            }
            db.commit();
        }
    }
    @Test void exactSameRoomMoveOverlapWithOwnSourcePreservesOffsetsAndHistoricalReceiptAfterZoneChange()throws Exception{
        var review=body(review(A,OWNER,at(1,9,15),at(1,9,45)).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.originalReservationId").value(ORIGINAL.toString()))
            .andExpect(jsonPath("$.reviewedOriginalRevision").value(0))
            .andExpect(jsonPath("$.source.timezone").value(ZONE)).andExpect(jsonPath("$.target.timezone").value(ZONE)));
        assertThat(review.toString()).doesNotContain(OWNER,"ownerSubject");
        assertThat(OffsetDateTime.parse(review.path("source").path("startsAt").asText())).isEqualTo(at(1,9,0));
        assertThat(OffsetDateTime.parse(review.path("target").path("startsAt").asText())).isEqualTo(at(1,9,15));
        String input=input(review);
        try(var db=owner()){execute(db,"update school set timezone='UTC' where id=?",A);}
        move(A,OWNER,input).andExpect(status().isConflict());
        assertOriginal(A,true);assertThat(audits(A,MOVE_ACTION)).isZero();
        try(var db=owner()){execute(db,"update school set timezone=? where id=?",ZONE,A);}
        var receipt=body(move(A,OWNER,input).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.destinationCancelled").value(false)));
        UUID dest=UUID.fromString(receipt.path("destinationReservationId").asText());
        assertThat(dest).isNotEqualTo(ORIGINAL);assertOriginal(A,false);
        assertThat(body(receipt(A,OWNER,review).andExpect(status().isOk()))).isEqualTo(receipt);
        try(var db=owner()){execute(db,"update school set timezone='UTC' where id=?",A);}
        assertThat(body(move(A,OWNER,input).andExpect(status().isOk()))).isEqualTo(receipt);
        assertThat(body(receipt(A,OWNER,review).andExpect(status().isOk()))).isEqualTo(receipt);
        req(put(base(A,ROOM)+"/"+dest+"/cancellation"),OWNER,"{\"expectedRevision\":0}").andExpect(status().isOk());
        move(A,OWNER,input).andExpect(status().isOk()).andExpect(jsonPath("$.destinationCancelled").value(true));
        receipt(A,OWNER,review).andExpect(status().isOk()).andExpect(jsonPath("$.destinationCancelled").value(true));
        assertThat(audits(A,"facility.reservation.booked")).isEqualTo(1);
        assertThat(audits(A,"facility.reservation.cancelled")).isEqualTo(2);
        assertThat(audits(A,MOVE_ACTION)).isEqualTo(1);
        assertThat(countRows(A)).isEqualTo(3);
        receipt(A,PEER,review).andExpect(status().isNotFound());
        receipt(B,OWNER,review).andExpect(status().isNotFound());
        try(var db=owner()){execute(db,"delete from membership_role where school_id=? and subject=? and role_id=?",A,OWNER,BOOK_ROLE);}
        receipt(A,OWNER,review).andExpect(status().isForbidden());
        move(A,OWNER,input).andExpect(status().isForbidden());
    }
    @Test void strictReviewWrongScopeOccupiedTimeStaleAndLegacyCancelLeaveNoReplacement()throws Exception{
        review(STALE,PEER,at(1,10,0),at(1,10,30)).andExpect(status().isNotFound());
        review(STALE,MANAGER,at(1,10,0),at(1,10,30)).andExpect(status().isForbidden());
        review(STALE,READER,at(1,10,0),at(1,10,30)).andExpect(status().isForbidden());
        req(get(base(STALE,OTHER_ROOM)+"/"+ORIGINAL+"/reschedule-review").param("startsAt",format(at(1,10,0))).param("endsAt",format(at(1,10,30))),OWNER,null).andExpect(status().isNotFound());
        review(STALE,OWNER,at(1,11,0),at(1,11,30)).andExpect(status().isConflict());
        review(STALE,OWNER,at(1,9,0),at(1,9,30)).andExpect(status().isConflict());
        review(STALE,OWNER,at(91,10,0),at(91,10,30)).andExpect(status().isBadRequest());
        review(STALE,OWNER,at(1,10,0),at(1,10,10)).andExpect(status().isBadRequest());
        review(STALE,OWNER,at(1,10,0).withOffsetSameLocal(ZoneOffset.UTC),at(1,10,30).withOffsetSameLocal(ZoneOffset.UTC)).andExpect(status().isBadRequest());
        var r=body(review(STALE,OWNER,at(1,10,0),at(1,10,30)).andExpect(status().isOk()));
        String input=input(r);
        for(String malformed:List.of("{}","null",input+" {}",input.replace("timezone","unknown"),input.replace("{","{\"timezone\":\"UTC\","),input.replace(r.path("fingerprint").asText(),"A".repeat(64))))
            move(STALE,OWNER,malformed).andExpect(status().isBadRequest());
        req(post(path(STALE)+"/reschedule").param("unknown","1"),OWNER,input).andExpect(status().isBadRequest());
        req(post(path(STALE)+"/reschedule").queryParam("unknown","1"),OWNER,input).andExpect(status().isBadRequest());
        req(get(path(STALE)+"/reschedule-review").param("startsAt",format(at(1,10,0)),format(at(1,10,0))).param("endsAt",format(at(1,10,30))),OWNER,null).andExpect(status().isBadRequest());
        req(get(path(STALE)+"/reschedule-review").param("startsAt",format(at(1,10,0))).param("endsAt",format(at(1,10,30))).param("extra","1"),OWNER,null).andExpect(status().isBadRequest());
        move(STALE,OWNER,input.replace("10:00:00","10:15:00")).andExpect(status().isConflict());
        req(put(base(STALE,ROOM)+"/"+ORIGINAL+"/cancellation"),OWNER,"{\"expectedRevision\":0}").andExpect(status().isOk());
        move(STALE,OWNER,input).andExpect(status().isConflict());
        receipt(STALE,OWNER,r).andExpect(status().isNotFound());
        assertOriginal(STALE,false);assertThat(countRows(STALE)).isEqualTo(2);assertThat(audits(STALE,MOVE_ACTION)).isZero();
    }
    @Test void callerSuppliedLegacyOperationCollisionAndPartialAuditDoNotReleaseOriginal()throws Exception{
        var r=body(review(COLLISION,OWNER,at(1,10,0),at(1,10,30)).andExpect(status().isOk()));
        UUID op=derived("eduverse-facility-move-operation-v1:",r.path("fingerprint").asText());
        String nativeBody="""
            {"startsAt":"%s","endsAt":"%s","operationId":"%s"}
            """.formatted(format(at(2,13,0)),format(at(2,13,30)),op);
        req(post(base(COLLISION,ROOM)),OWNER,nativeBody).andExpect(status().isCreated());
        move(COLLISION,OWNER,input(r)).andExpect(status().isConflict());
        assertOriginal(COLLISION,true);assertThat(countRows(COLLISION)).isEqualTo(3);assertThat(audits(COLLISION,MOVE_ACTION)).isZero();
        var partial=body(review(PARTIAL,OWNER,at(1,10,0),at(1,10,30)).andExpect(status().isOk()));
        try(var db=owner()){insertMarker(db,PARTIAL,partial);}
        move(PARTIAL,OWNER,input(partial)).andExpect(status().isConflict());
        assertOriginal(PARTIAL,true);assertThat(countRows(PARTIAL)).isEqualTo(2);assertThat(audits(PARTIAL,MOVE_ACTION)).isEqualTo(1);
    }
    @Test void twoConcurrentExactMovesCreateOnlyOneReplacementAndReceipt()throws Exception{
        var review=body(review(RACE,OWNER,at(1,10,0),at(1,10,30)).andExpect(status().isOk()));
        try(var block=owner();var pool=Executors.newFixedThreadPool(2)){
            block.setAutoCommit(false);
            execute(block,"select id from school_facility where school_id=? and category_id=? and id=? for update",RACE,CATEGORY,ROOM);
            var a=pool.submit(()->move(RACE,OWNER,input(review)).andReturn().getResponse());
            var b=pool.submit(()->move(RACE,OWNER,input(review)).andReturn().getResponse());
            try{await(block,"school_facility");}finally{block.rollback();}
            var first=a.get(15,TimeUnit.SECONDS);var second=b.get(15,TimeUnit.SECONDS);
            assertThat(List.of(first.getStatus(),second.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(json.readTree(first.getContentAsString())).isEqualTo(json.readTree(second.getContentAsString()));
        }
        assertOriginal(RACE,false);assertThat(countRows(RACE)).isEqualTo(3);assertThat(audits(RACE,MOVE_ACTION)).isEqualTo(1);
    }
    @Test void roleLossAtRoomAndLateDeterministicAuditWaitRollsBackBothNativeChanges()throws Exception{
        for(UUID school:List.of(WAIT,LATE)){
            var review=body(review(school,OWNER,at(1,10,0),at(1,10,30)).andExpect(status().isOk()));
            try(var block=owner();var pool=Executors.newSingleThreadExecutor()){
                block.setAutoCommit(false);
                if(school.equals(WAIT))execute(block,"select id from school_facility where school_id=? and category_id=? and id=? for update",school,CATEGORY,ROOM);
                else insertMarker(block,school,review);
                var pending=pool.submit(()->move(school,OWNER,input(review)).andReturn().getResponse());
                try{
                    await(block,school.equals(WAIT)?"school_facility":"insert into audit_event");
                    try(var other=owner()){execute(other,"delete from membership_role where school_id=? and subject=? and role_id=?",school,OWNER,BOOK_ROLE);}
                }finally{block.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }
            assertOriginal(school,true);assertThat(countRows(school)).isEqualTo(2);
            assertThat(audits(school,"facility.reservation.cancelled")).isZero();assertThat(audits(school,"facility.reservation.booked")).isZero();
            assertThat(audits(school,MOVE_ACTION)).isZero();
        }
    }
    private OffsetDateTime at(int day,int hour,int min){return today.plusDays(day).atTime(hour,min).atOffset(ZoneOffset.of("+05:30"));}
    private static String format(OffsetDateTime value){return DateTimeFormatter.ISO_OFFSET_DATE_TIME.format(value);}
    private static String base(UUID school,UUID room){return "/api/v1/schools/"+school+"/facilities/categories/"+CATEGORY+"/items/"+room+"/reservations";}
    private static String path(UUID school){return base(school,ROOM)+"/"+ORIGINAL;}
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions review(UUID school,String actor,OffsetDateTime start,OffsetDateTime end)throws Exception{
        return req(get(path(school)+"/reschedule-review").param("startsAt",format(start)).param("endsAt",format(end)),actor,null);
    }
    private ResultActions move(UUID school,String actor,String input)throws Exception{return req(post(path(school)+"/reschedule"),actor,input);}
    private ResultActions receipt(UUID school,String actor,JsonNode review)throws Exception{
        var target=review.path("target");
        return req(get(path(school)+"/reschedule-receipt").param("startsAt",target.path("startsAt").asText()).param("endsAt",target.path("endsAt").asText())
            .param("timezone",target.path("timezone").asText()).param("expectedFingerprint",review.path("fingerprint").asText()),actor,null);
    }
    private JsonNode body(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString());}
    private String input(JsonNode review)throws Exception{
        var target=review.path("target");
        return json.writeValueAsString(json.createObjectNode().put("startsAt",target.path("startsAt").asText()).put("endsAt",target.path("endsAt").asText())
            .put("timezone",target.path("timezone").asText()).put("expectedFingerprint",review.path("fingerprint").asText()));
    }
    private static void booking(Connection db,UUID school,UUID room,UUID id,UUID op,String actor,OffsetDateTime start,OffsetDateTime end)throws Exception{
        execute(db,"insert into school_facility_reservation(school_id,category_id,facility_id,id,operation_id,owner_subject,starts_at,ends_at,timezone,starts_offset_seconds,ends_offset_seconds) values (?,?,?,?,?,?,?,?,?,?,?)",
            school,CATEGORY,room,id,op,actor,start,end,ZONE,start.getOffset().getTotalSeconds(),end.getOffset().getTotalSeconds());
    }
    private static UUID derived(String namespace,String fp)throws Exception{
        byte[] d=MessageDigest.getInstance("SHA-256").digest((namespace+fp).getBytes(StandardCharsets.US_ASCII));d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);
        var b=ByteBuffer.wrap(d);return new UUID(b.getLong(),b.getLong());
    }
    private static void insertMarker(Connection db,UUID school,JsonNode review)throws Exception{
        var fp=review.path("fingerprint").asText();
        execute(db,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,?,?,?)",
            derived("eduverse-facility-move-audit-v1:",fp),school,OWNER,MOVE_ACTION,derived("eduverse-facility-move-reservation-v1:",fp),ORIGINAL);
    }
    private static void assertOriginal(UUID school,boolean active)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school_facility_reservation where school_id=? and category_id=? and facility_id=? and id=? and owner_subject=? and state=? and revision=?",
                school,CATEGORY,ROOM,ORIGINAL,OWNER,active?"BOOKED":"CANCELLED",active?0:1)).isEqualTo(1);
        }
    }
    private static long countRows(UUID school)throws Exception{try(var db=owner()){return count(db,"select count(*) from school_facility_reservation where school_id=?",school);}}
    private static long audits(UUID school,String action)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action=?",school,action);}}
    private static void await(Connection blocker,String query)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+query+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f06c-8f27-4018-8000-%012d".formatted(n));}
}
