package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolFacilitiesTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://localhost:5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class OwnUpcomingFacilityReservationsTest {
    private static final ZoneOffset OFFSET=ZoneOffset.of("+05:30");
    private static final String ZONE="Asia/Kolkata";
    private static final String OWNER="own-facility-window-synthetic-booker", PEER="own-facility-window-synthetic-peer",
        READER="own-facility-window-synthetic-schedule-reader", MANAGER="own-facility-window-synthetic-manager";
    private static final UUID EAST=id(1), WEST=id(2), CATEGORY=id(3), ROOM=id(4), OTHER_ROOM=id(5), OVERFLOW_ROOM=id(6);
    private static final UUID EARLY=id(90), LATE=id(10), OTHER=id(11), CANCELLED=id(12), PAST=id(13),
        OUTSIDE=id(14), OTHER_FACILITY_BOOKING=id(15);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper mapper;
    private LocalDate today;

    @BeforeAll
    void seedSyntheticSchools()throws Exception {
        try(var db=db();var s=db.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone 'Asia/Kolkata')::date")){
            assertThat(r.next()).isTrue();
            today=r.getObject(1,LocalDate.class);
        }
        for(var school:new UUID[]{EAST,WEST}){
            try(var db=db()){
                db.setAutoCommit(false);
                scope(db,school);
                update(db,"""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values (?,?,'Synthetic own room window','#164E63','Asia/Kolkata','en-IN',false)
                    """,school,"synthetic-own-facility-"+school);
                update(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'facilities',true,1)",school);
                grant(db,school,OWNER,"facilities.reservations.book");
                grant(db,school,PEER,"facilities.reservations.book");
                grant(db,school,READER,"facilities.reservations.read");
                grant(db,school,MANAGER,"facilities.reservations.manage");
                update(db,"insert into school_facility_category(school_id,id,code,label) values (?,?,'SYN-CAT','Synthetic category')",school,CATEGORY);
                room(db,school,ROOM,"SYN-ROOM");
                room(db,school,OTHER_ROOM,"SYN-OTHER");
                room(db,school,OVERFLOW_ROOM,"SYN-OVERFLOW");
                if(school.equals(EAST)){
                    booking(db,school,ROOM,EARLY,OWNER,at(1,9,0),false);
                    booking(db,school,ROOM,LATE,OWNER,at(2,11,0),false);
                    booking(db,school,ROOM,OTHER,PEER,at(1,10,0),false);
                    booking(db,school,ROOM,CANCELLED,OWNER,at(1,11,0),true);
                    booking(db,school,ROOM,PAST,OWNER,at(0,0,0),false);
                    booking(db,school,ROOM,OUTSIDE,OWNER,at(4,0,0),false);
                    booking(db,school,OTHER_ROOM,OTHER_FACILITY_BOOKING,OWNER,at(1,9,0),false);
                } else {
                    // Same UUIDs in another school must not alias the selected school or original clock.
                    booking(db,school,ROOM,EARLY,OWNER,at(1,20,0),false);
                }
                db.commit();
            }
        }
    }

    @Test
    void ownRoomWindowReturnsOnlyFutureOwnedStartsInOrderAndRechecksAuthority()throws Exception {
        String at=path(EAST,CATEGORY,ROOM);
        LocalDate end=today.plusDays(3);
        long eastAudit=count(EAST,"audit_event"),westAudit=count(WEST,"audit_event");
        long eastBookings=count(EAST,"school_facility_reservation"),westBookings=count(WEST,"school_facility_reservation");
        JsonNode own=read(at,OWNER,today,end);
        assertThat(keys(own)).containsExactlyInAnyOrder("schoolId","categoryId","facilityId","from","to","windowTimezone","reservations");
        assertThat(own.path("schoolId").asText()).isEqualTo(EAST.toString());
        assertThat(own.path("facilityId").asText()).isEqualTo(ROOM.toString());
        assertThat(own.path("categoryId").asText()).isEqualTo(CATEGORY.toString());
        assertThat(own.path("from").asText()).isEqualTo(today.toString());
        assertThat(own.path("to").asText()).isEqualTo(end.toString());
        assertThat(own.path("windowTimezone").asText()).isEqualTo(ZONE);
        assertThat(own.path("reservations").size()).isEqualTo(2);
        assertOwnRow(own.path("reservations").get(0),EARLY,at(1,9,0));
        assertOwnRow(own.path("reservations").get(1),LATE,at(2,11,0));
        JsonNode west=read(path(WEST,CATEGORY,ROOM),OWNER,today,end);
        assertThat(west.path("schoolId").asText()).isEqualTo(WEST.toString());
        assertOwnRow(west.path("reservations").get(0),EARLY,at(1,20,0));
        assertThat(west.path("reservations").size()).isEqualTo(1);
        JsonNode otherRoom=read(path(EAST,CATEGORY,OTHER_ROOM),OWNER,today,end);
        assertOwnRow(otherRoom.path("reservations").get(0),OTHER_FACILITY_BOOKING,at(1,9,0));
        assertThat(otherRoom.path("reservations").size()).isEqualTo(1);
        var peer=read(at,PEER,today,end).path("reservations");
        assertThat(peer.size()).isEqualTo(1);
        assertOwnRow(peer.get(0),OTHER,at(1,10,0));
        assertThat(read(at,OWNER,today.plusDays(3),end).path("reservations").size()).isZero();
        readFailure(window(at,today,end),READER,403);
        readFailure(window(at,today,end),MANAGER,403);
        readFailure(window(path(id(99),CATEGORY,ROOM),today,end),OWNER,403);
        readFailure(window(path(EAST,id(98),ROOM),today,end),OWNER,404);
        readFailure(window(path(EAST,CATEGORY,id(97)),today,end),OWNER,404);
        mvc.perform(window(at,today,end)).andExpect(status().isUnauthorized());

        readFailure(window(at,today.minusDays(1),end),OWNER,400);
        readFailure(window(at,today,today.plusDays(31)),OWNER,400);
        readFailure(window(at,today.plusDays(89),today.plusDays(91)),OWNER,400);
        readFailure(window(at,end,today),OWNER,400);
        readFailure(window(at,today,end).param("after",EARLY.toString()),OWNER,400);
        readFailure(window(at,today,end).param("from",end.toString()),OWNER,400);
        readFailure(get(at).param("from",today+"+05:30").param("to",end.toString()),OWNER,400);
        alter(EAST,"update school_membership set active=false where school_id=? and subject=?",EAST,OWNER);
        try{readFailure(window(at,today,end),OWNER,403);}
        finally{alter(EAST,"update school_membership set active=true where school_id=? and subject=?",EAST,OWNER);}
        alter(EAST,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='facilities'",EAST);
        try{readFailure(window(at,today,end),OWNER,403);}
        finally{alter(EAST,"update school_module_setting set enabled=true,revision=revision+1 where school_id=? and module_key='facilities'",EAST);}
        assertThat(count(EAST,"audit_event")).isEqualTo(eastAudit);
        assertThat(count(WEST,"audit_event")).isEqualTo(westAudit);
        assertThat(count(EAST,"school_facility_reservation")).isEqualTo(eastBookings);
        assertThat(count(WEST,"school_facility_reservation")).isEqualTo(westBookings);
    }

    @Test
    void ownWindowRefusesOverflowRatherThanReturningTruncatedOrFalseEmpty()throws Exception {
        fillOverflow(0,100);
        var path=path(EAST,CATEGORY,OVERFLOW_ROOM);
        long audit=count(EAST,"audit_event");
        long bookings=count(EAST,"school_facility_reservation");
        var exact=read(path,OWNER,today.plusDays(5),today.plusDays(7)).path("reservations");
        assertThat(exact.size()).isEqualTo(100);
        assertOwnRow(exact.get(0),id(1000),at(5,0,0));
        assertOwnRow(exact.get(99),id(1099),at(7,1,30));
        assertThat(count(EAST,"school_facility_reservation")).isEqualTo(bookings);
        fillOverflow(100,101);
        readFailure(window(path,today.plusDays(5),today.plusDays(7)),OWNER,422);
        assertThat(read(path,PEER,today.plusDays(5),today.plusDays(7)).path("reservations").size()).isZero();
        assertThat(count(EAST,"school_facility_reservation")).isEqualTo(bookings+1);
        assertThat(count(EAST,"audit_event")).isEqualTo(audit);
    }

    private void fillOverflow(int from,int to)throws Exception{
        try(var db=db()){
            db.setAutoCommit(false);
            scope(db,EAST);
            for(int n=from;n<to;n++) booking(db,EAST,OVERFLOW_ROOM,id(1000+n),OWNER,at(5+n/48,(n%48)/2,(n%2)*30),false);
            db.commit();
        }
    }
    private static Set<String> keys(JsonNode input) {
        var keys=new TreeSet<String>();
        input.fieldNames().forEachRemaining(keys::add);
        return keys;
    }
    private static void assertOwnRow(JsonNode row,UUID id,OffsetDateTime start) {
        assertThat(keys(row)).containsExactlyInAnyOrder("id","startsAt","endsAt","timezone","state","revision");
        assertThat(row.path("id").asText()).isEqualTo(id.toString());
        assertThat(OffsetDateTime.parse(row.path("startsAt").asText())).isEqualTo(start);
        assertThat(OffsetDateTime.parse(row.path("endsAt").asText())).isEqualTo(start.plusMinutes(15));
        assertThat(row.path("timezone").asText()).isEqualTo(ZONE);
        assertThat(row.path("state").asText()).isEqualTo("BOOKED");
        assertThat(row.path("revision").asLong()).isZero();
    }
    private OffsetDateTime at(int day,int hour,int minute){return today.plusDays(day).atTime(hour,minute).atOffset(OFFSET);}
    private static String path(UUID school,UUID category,UUID room){
        return "/api/v1/schools/"+school+"/facilities/categories/"+category+"/items/"+room+"/reservations/mine/upcoming";
    }
    private static MockHttpServletRequestBuilder window(String path,LocalDate from,LocalDate to){
        return get(path).param("from",from.toString()).param("to",to.toString());
    }
    private ResultActions invoke(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode read(String path,String actor,LocalDate from,LocalDate to)throws Exception{
        return mapper.readTree(invoke(window(path,from,to),actor).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString());
    }
    private void readFailure(MockHttpServletRequestBuilder request,String actor,int expected)throws Exception{
        invoke(request,actor).andExpect(status().is(expected)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
    }

    private static UUID id(long n){return new UUID(0xadd016ac117e4bf1L,0x8000000000000000L+n);}
    private static Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
            System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void scope(Connection db,UUID school)throws Exception {
        update(db,"select set_config('eduverse.school_id',?,true)",school.toString());
    }
    private static void update(Connection db,String q,Object... args)throws Exception {
        try(var s=db.prepareStatement(q)){
            for(int n=0;n<args.length;n++)s.setObject(n+1,args[n]);
            s.execute();
        }
    }
    private static void alter(UUID school,String q,Object... args)throws Exception {
        try(var db=db()){db.setAutoCommit(false);scope(db,school);update(db,q,args);db.commit();}
    }
    private static void grant(Connection db,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        update(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        update(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        update(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        update(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static void room(Connection db,UUID school,UUID room,String code)throws Exception {
        update(db,"insert into school_facility(school_id,category_id,id,code,label,capacity) values (?,?,?,?,'Synthetic room',30)",
            school,CATEGORY,room,code);
    }
    private static void booking(Connection db,UUID school,UUID room,UUID id,String actor,OffsetDateTime start,boolean cancelled)throws Exception {
        update(db,"""
            insert into school_facility_reservation(school_id,category_id,facility_id,id,operation_id,owner_subject,
                starts_at,ends_at,starts_offset_seconds,ends_offset_seconds,timezone,state,revision)
            values (?,?,?,?,?,?,?,?,19800,19800,'Asia/Kolkata',?,?)
            """,school,CATEGORY,room,id,id,actor,start,start.plusMinutes(15),cancelled?"CANCELLED":"BOOKED",cancelled?1:0);
    }
    private static long count(UUID school,String relation)throws Exception {
        if(!Set.of("audit_event","school_facility_reservation").contains(relation))throw new AssertionError("Unexpected fixture table");
        try(var db=db()){
            db.setAutoCommit(false);
            scope(db,school);
            try(var s=db.prepareStatement("select count(*) from "+relation+" where school_id=?")){
                s.setObject(1,school);
                try(var r=s.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
            } finally{db.rollback();}
        }
    }
}
