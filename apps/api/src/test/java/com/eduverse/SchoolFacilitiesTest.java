package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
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
import org.springframework.web.server.ResponseStatusException;

import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolFacilitiesTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolFacilitiesTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2);
    private static final String ROOT="/api/v1/schools/"+CEDAR+"/facilities";
    private static final String CATEGORIES=ROOT+"/categories";
    private static final String CAT_READ="facility-synthetic-catalog-reader", CAT_EDIT="facility-synthetic-catalog-admin";
    private static final String LIST="facility-synthetic-schedule-reader", BOOKER="facility-synthetic-booker";
    private static final String OTHER="facility-synthetic-peer", MANAGER="facility-synthetic-scheduler";
    private static final String TZ="Asia/Kolkata";
    private static final ZoneOffset OFFSET=ZoneOffset.of("+05:30");
    private static final DateTimeFormatter INSTANT_INPUT=DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ssXXX");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }
    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var statement=c.createStatement()){
            for(UUID school:List.of(CEDAR,WILLOW)){
                statement.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic facility school','#164E63','%s','en-IN',false)
                    """.formatted(school,school.equals(CEDAR)?"synthetic-facilities-cedar":"synthetic-facilities-willow",TZ));
                grant(statement,school,CAT_READ,"facilities.catalog.read");grant(statement,school,CAT_EDIT,"facilities.catalog.manage");
                grant(statement,school,LIST,"facilities.reservations.read");grant(statement,school,BOOKER,"facilities.reservations.book");
                grant(statement,school,OTHER,"facilities.reservations.book");grant(statement,school,MANAGER,"facilities.reservations.manage");
            }
        }
    }

    @Test
    void scopeReviewedTimeOverlapAndState() throws Exception {
        mvc.perform(get(ROOT+"/capabilities")).andExpect(status().isUnauthorized());
        act(get(ROOT+"/capabilities"),CAT_READ,null).andExpect(status().isForbidden());
        for(UUID sid:List.of(CEDAR,WILLOW))
            execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+sid+"','facilities',true,1)");
        var today=schoolDay();
        act(get(ROOT+"/capabilities"),BOOKER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canBook").value(true)).andExpect(jsonPath("$.canReadReservations").value(false))
            .andExpect(jsonPath("$.canManageReservations").value(false)).andExpect(jsonPath("$.timezone").value(TZ));
        act(get(ROOT+"/capabilities"),MANAGER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canBook").value(false)).andExpect(jsonPath("$.canManageReservations").value(true));
        act(get(CATEGORIES),BOOKER,null).andExpect(status().isForbidden());
        act(post(CATEGORIES),CAT_READ,"{\"code\":\"LAB\",\"label\":\"Lab\"}").andExpect(status().isForbidden());
        act(post(CATEGORIES),CAT_EDIT,"{\"code\":\"LAB\",\"label\":\"Lab\",\"label\":\"Another\"}").andExpect(status().isBadRequest());
        String category=create(CATEGORIES,CAT_EDIT,"{\"code\":\" lab \",\"label\":\"Laboratories\"}");
        String rooms=CATEGORIES+"/"+category+"/items";
        act(post(CATEGORIES),CAT_EDIT,"{\"code\":\"LAB\",\"label\":\"Duplicate\"}").andExpect(status().isConflict());
        act(get(CATEGORIES).param("limit","101"),CAT_READ,null).andExpect(status().isBadRequest());
        act(get(CATEGORIES),CAT_READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].code").value("LAB"));
        act(post(rooms),CAT_EDIT,"{\"code\":\"LAB-A\",\"label\":\"Lab A\",\"capacity\":\"20\"}").andExpect(status().isBadRequest());
        act(post(rooms),CAT_EDIT,"{\"code\":\"LAB-A\",\"label\":\"Lab A\",\"capacity\":10001}").andExpect(status().isBadRequest());
        String facility=create(rooms,CAT_EDIT,"{\"code\":\"lab.a\",\"label\":\"Lab A\",\"capacity\":20}");
        String base=rooms+"/"+facility, slots=base+"/reservations";
        String otherCategory=create(CATEGORIES,CAT_EDIT,"{\"code\":\"SPORT\",\"label\":\"Sports\"}");
        String otherRooms=CATEGORIES+"/"+otherCategory+"/items";
        act(post(otherRooms),CAT_EDIT,"{\"code\":\"LAB.A\",\"label\":\"Duplicate\",\"capacity\":100}").andExpect(status().isConflict());
        String otherRoom=create(otherRooms,CAT_EDIT,"{\"code\":\"SPORT-1\",\"label\":\"Court\",\"capacity\":100}");
        act(get(base),CAT_READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.code").value("LAB.A"))
            .andExpect(jsonPath("$.state").value("AVAILABLE")).andExpect(jsonPath("$.capacity").value(20));
        act(get(other(base)),CAT_READ,null).andExpect(status().isNotFound());
        act(get(otherRooms+"/"+facility),CAT_READ,null).andExpect(status().isNotFound());
        act(put(base+"/details"),CAT_EDIT,"{\"label\":\"Revised lab\",\"capacity\":22,\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        act(put(base+"/details"),CAT_EDIT,"{\"label\":\"Revised lab\",\"capacity\":22,\"expectedRevision\":0}")
            .andExpect(status().isConflict());
        act(put(CATEGORIES+"/"+category),CAT_EDIT,"{\"label\":\"Labs\",\"enabled\":false,\"expectedRevision\":0}")
            .andExpect(status().isOk());
        act(post(rooms),CAT_EDIT,"{\"code\":\"NEW-LAB\",\"label\":\"New lab\",\"capacity\":30}").andExpect(status().isNotFound());

        var scheduled=today.plusDays(1);
        var from=scheduled.atTime(10,0).atOffset(OFFSET);
        var tenThirty=from.plusMinutes(30);
        UUID op=UUID.randomUUID();
        String firstBooking=booking(from,tenThirty,op);
        act(post(slots),LIST,firstBooking).andExpect(status().isForbidden());
        act(post(slots),MANAGER,firstBooking).andExpect(status().isForbidden());
        act(post(other(slots)),BOOKER,firstBooking).andExpect(status().isNotFound());
        act(post(slots),BOOKER,booking(from.withOffsetSameLocal(ZoneOffset.UTC),tenThirty.withOffsetSameLocal(ZoneOffset.UTC),op))
            .andExpect(status().isBadRequest());
        act(post(slots),BOOKER,booking(from,from.plusMinutes(14),op)).andExpect(status().isBadRequest());
        act(post(slots),BOOKER,booking(from,from.plusHours(9),op)).andExpect(status().isBadRequest());
        act(post(slots),BOOKER,booking(from.plusDays(90),tenThirty.plusDays(90),op)).andExpect(status().isBadRequest());
        act(post(slots),BOOKER,booking(from.minusDays(2),tenThirty.minusDays(2),op)).andExpect(status().isBadRequest());
        var saved=create(slots,BOOKER,firstBooking);
        act(post(slots),BOOKER,firstBooking).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(saved))
            .andExpect(jsonPath("$.revision").value(0));
        act(post(slots),OTHER,firstBooking).andExpect(status().isConflict());
        act(post(slots),BOOKER,booking(from.withOffsetSameInstant(ZoneOffset.UTC),tenThirty.withOffsetSameInstant(ZoneOffset.UTC),op))
            .andExpect(status().isConflict());
        act(post(slots),BOOKER,booking(from,tenThirty.plusMinutes(1),op)).andExpect(status().isConflict());
        act(post(slots),OTHER,booking(from.plusMinutes(15),tenThirty.plusMinutes(15),UUID.randomUUID())).andExpect(status().isConflict());
        var adjacent=create(slots,OTHER,booking(tenThirty,tenThirty.plusMinutes(30),UUID.randomUUID()));
        act(schedule(slots,scheduled,scheduled),BOOKER,null).andExpect(status().isForbidden());
        act(schedule(slots,scheduled,scheduled.plusDays(31)),LIST,null).andExpect(status().isBadRequest());
        act(schedule(slots,scheduled.plusDays(1),scheduled),LIST,null).andExpect(status().isBadRequest());
        act(schedule(other(slots),scheduled,scheduled),LIST,null).andExpect(status().isNotFound());
        var rows=parse(act(schedule(slots,scheduled,scheduled),LIST,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(2)));
        var fields=new ArrayList<String>();rows.get(0).fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","startsAt","endsAt","state","timezone","revision");
        assertThat(OffsetDateTime.parse(rows.get(0).get("startsAt").asText()).toInstant()).isIn(from.toInstant(),tenThirty.toInstant());
        for(var row:rows){
            var expectedStart=row.get("id").asText().equals(saved)?from:tenThirty;
            assertThat(row.get("startsAt").asText()).isEqualTo(expectedStart.format(INSTANT_INPUT));
            assertThat(row.get("endsAt").asText()).isEqualTo(expectedStart.plusMinutes(30).format(INSTANT_INPUT));
        }
        assertThat(rows.toString()).doesNotContain(BOOKER,OTHER,op.toString());
        var first=parse(act(schedule(slots,scheduled,scheduled).param("limit","1"),LIST,null).andExpect(status().isOk())).get(0).get("id").asText();
        act(schedule(slots,scheduled,scheduled).param("after",first),LIST,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(first.equals(saved)?adjacent:saved));
        act(put(base+"/state"),CAT_EDIT,state("UNAVAILABLE",1)).andExpect(status().isConflict());
        String ownCancellation=slots+"/"+saved+"/own-cancellation";
        act(get(ownCancellation),BOOKER,null).andExpect(status().isNotFound()).andExpect(content().string(""));
        act(put(cancellation(slots,saved)),OTHER,revision(0)).andExpect(status().isNotFound());
        act(put(cancellation(slots,saved)),BOOKER,revision(0)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        act(put(cancellation(slots,saved)),BOOKER,revision(0)).andExpect(status().isConflict());
        act(put(cancellation(slots,adjacent)),MANAGER,revision(0)).andExpect(status().isOk());
        long events=countFacilityAudit();
        assertThat(events).isGreaterThanOrEqualTo(2);
        var receipt=parse(act(get(ownCancellation),BOOKER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(3)));
        assertThat(receipt.path("id").asText()).isEqualTo(saved);
        assertThat(receipt.path("state").asText()).isEqualTo("CANCELLED");
        assertThat(receipt.path("revision").asInt()).isEqualTo(1);
        for(String peer:List.of(OTHER,LIST,MANAGER))
            act(get(ownCancellation),peer,null).andExpect(status().isNotFound()).andExpect(content().string(""))
                .andExpect(header().string("Cache-Control","no-store"));
        for(String wrong:List.of(other(ownCancellation),ownCancellation.replace(facility,id(900).toString()),
            slots+"/"+adjacent+"/own-cancellation"))
            act(get(wrong),BOOKER,null).andExpect(status().isNotFound()).andExpect(content().string(""));
        String roleGrant=" where school_id='"+CEDAR+"' and subject='"+BOOKER+"'";
        execute("update school_membership set active=false"+roleGrant);
        try {
            act(get(ownCancellation),BOOKER,null).andExpect(status().isNotFound()).andExpect(content().string(""));
        } finally {execute("update school_membership set active=true"+roleGrant);}
        act(get(ownCancellation),BOOKER,null).andExpect(status().isOk());
        String module=" where school_id='"+CEDAR+"' and module_key='facilities'";
        execute("update school_module_setting set enabled=false"+module);
        try {
            act(get(ownCancellation),BOOKER,null).andExpect(status().isNotFound()).andExpect(content().string(""));
        } finally {execute("update school_module_setting set enabled=true"+module);}
        act(get(ownCancellation),BOOKER,null).andExpect(status().isOk());
        assertThat(countFacilityAudit()).isEqualTo(events);
        act(post(slots),BOOKER,firstBooking).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        act(put(base+"/state"),CAT_EDIT,state("RETIRED",1)).andExpect(status().isConflict());
        act(put(base+"/state"),CAT_EDIT,state("UNAVAILABLE",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        act(post(slots),BOOKER,booking(from,tenThirty,UUID.randomUUID())).andExpect(status().isConflict());
        act(put(base+"/state"),CAT_EDIT,state("RETIRED",2)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        act(put(base+"/state"),CAT_EDIT,state("AVAILABLE",3)).andExpect(status().isConflict());

        var race=otherRooms+"/"+otherRoom+"/reservations";
        assertThat(concurrent(post(race),BOOKER,booking(from,tenThirty,UUID.randomUUID()),post(race),OTHER,
            booking(from.plusMinutes(10),tenThirty.plusMinutes(10),UUID.randomUUID()))).containsExactlyInAnyOrder(201,409);
        act(schedule(race,scheduled,scheduled),LIST,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        var fresh=create(otherRooms,CAT_EDIT,"{\"code\":\"SPORT-2\",\"label\":\"Court two\",\"capacity\":100}");
        var freshFacility=otherRooms+"/"+fresh;
        var thirdStart=from.plusHours(3);
        var statuses=concurrent(post(freshFacility+"/reservations"),BOOKER,booking(thirdStart,thirdStart.plusMinutes(30),UUID.randomUUID()),
            put(freshFacility+"/state"),CAT_EDIT,state("UNAVAILABLE",0));
        if(statuses.get(0)==201)assertThat(statuses).containsExactly(201,409);
        else assertThat(statuses).containsExactly(409,200);
        execute("update school set timezone='UTC' where id='"+CEDAR+"'");
        act(post(slots),BOOKER,firstBooking).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+BOOKER+"'");
        act(post(slots),BOOKER,firstBooking).andExpect(status().isForbidden());
    }

    @Test
    void reviewedCapacityConflictLeavesAnExistingOwnReservationUnchanged() throws Exception {
        var school=UUID.randomUUID();
        try(var c=db();var sql=c.createStatement()) {
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','capacity-fixture-%s','Synthetic capacity school','#164E63','%s','en-IN',false)
                """.formatted(school,school,TZ));
            sql.execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision)
                values ('%s','facilities',true,1)
                """.formatted(school));
            grant(sql,school,CAT_EDIT,"facilities.catalog.manage");
            grant(sql,school,CAT_READ,"facilities.catalog.read");
            grant(sql,school,BOOKER,"facilities.reservations.book");
        }
        String categories="/api/v1/schools/"+school+"/facilities/categories";
        String category=create(categories,CAT_EDIT,"{\"code\":\"CAPACITY\",\"label\":\"Synthetic rooms\"}");
        String items=categories+"/"+category+"/items";
        String room=create(items,CAT_EDIT,"{\"code\":\"CAPACITY-1\",\"label\":\"Synthetic room\",\"capacity\":20}");
        String target=items+"/"+room, reservations=target+"/reservations";
        var day=schoolDay().plusDays(2);
        var start=day.atTime(10,0).atOffset(OFFSET);
        var end=start.plusMinutes(30);
        String reserved=create(reservations,BOOKER,booking(start,end,UUID.randomUUID()));
        String owned=reservations+"/mine/upcoming";
        var linkedWindow=parse(act(schedule(owned,day,day),BOOKER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(school.toString()))
            .andExpect(jsonPath("$.categoryId").value(category))
            .andExpect(jsonPath("$.facilityId").value(room))
            .andExpect(jsonPath("$.from").value(day.toString()))
            .andExpect(jsonPath("$.to").value(day.toString()))
            .andExpect(jsonPath("$.windowTimezone").value(TZ))
            .andExpect(jsonPath("$.reservations.length()").value(1))
            .andExpect(jsonPath("$.reservations[0].id").value(reserved))
            .andExpect(jsonPath("$.reservations[0].state").value("BOOKED"))
            .andExpect(jsonPath("$.reservations[0].timezone").value(TZ))
            .andExpect(jsonPath("$.reservations[0].revision").value(0))
            .andExpect(jsonPath("$.reservations[0].startsAt").value(start.format(INSTANT_INPUT)))
            .andExpect(jsonPath("$.reservations[0].endsAt").value(end.format(INSTANT_INPUT))));
        var before=parse(act(get(target),CAT_READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(room))
            .andExpect(jsonPath("$.categoryId").value(category))
            .andExpect(jsonPath("$.label").value("Synthetic room"))
            .andExpect(jsonPath("$.code").value("CAPACITY-1"))
            .andExpect(jsonPath("$.state").value("AVAILABLE"))
            .andExpect(jsonPath("$.capacity").value(20))
            .andExpect(jsonPath("$.revision").value(0)));
        var roomId=UUID.fromString(room);
        var categoryId=UUID.fromString(category);
        var reservationId=UUID.fromString(reserved);
        var priorAudit=roomCapacityAudit(school,roomId,reservationId);
        assertThat(priorAudit).contains(new CapacityAudit("facility.reservation.booked",BOOKER,reservationId,roomId));
        assertThat(priorAudit).noneMatch(event->event.action().equals("facility.edited"));

        // Two plans were prepared from the same exact review. Intentionally send them
        // in a fixed order: the stale CAS result must not depend on thread scheduling.
        long reviewed=before.path("revision").longValue();
        String first=capacityPlan(before.path("label").asText(),24,reviewed);
        String stale=capacityPlan(before.path("label").asText(),28,reviewed);
        act(put(target+"/details"),CAT_READ,first).andExpect(status().isForbidden());
        act(put(target+"/details"),CAT_EDIT,first).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$.id").value(room))
            .andExpect(jsonPath("$.revision").value(reviewed+1));
        act(put(target+"/details"),CAT_EDIT,stale).andExpect(status().isConflict());
        var after=parse(act(get(target),CAT_READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")));
        com.fasterxml.jackson.databind.node.ObjectNode expected=before.deepCopy();
        expected.put("capacity",24).put("revision",Math.toIntExact(reviewed+1));
        assertThat(after).isEqualTo(expected);
        assertThat(parse(act(schedule(owned,day,day),BOOKER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(linkedWindow);
        var expectedAudit=new ArrayList<>(priorAudit);
        expectedAudit.add(new CapacityAudit("facility.edited",CAT_EDIT,roomId,categoryId));
        assertThat(roomCapacityAudit(school,roomId,reservationId)).containsExactlyInAnyOrderElementsOf(expectedAudit);
    }

    private String capacityPlan(String label,int capacity,long revision) {
        return json.createObjectNode().put("label",label).put("capacity",capacity)
            .put("expectedRevision",revision).toString();
    }

    private record CapacityAudit(String action,String actor,UUID resource,UUID parent) {}

    private static List<CapacityAudit> roomCapacityAudit(UUID school,UUID room,UUID reservation) throws Exception {
        try(var c=db()) {
            c.setAutoCommit(false);
            try(var scope=c.prepareStatement("select set_config('eduverse.school_id',?,true)")) {
                scope.setString(1,school.toString());
                scope.execute();
            }
            try(var q=c.prepareStatement("""
                select action,actor_subject,resource_id,target_resource_id from audit_event
                where school_id=? and (resource_id in (?,?) or target_resource_id=?)
                """)) {
                q.setObject(1,school);
                q.setObject(2,room);
                q.setObject(3,reservation);
                q.setObject(4,room);
                try(var rows=q.executeQuery()) {
                    var result=new ArrayList<CapacityAudit>();
                    while(rows.next())result.add(new CapacityAudit(rows.getString(1),rows.getString(2),
                        rows.getObject(3,UUID.class),rows.getObject(4,UUID.class)));
                    return result;
                }
            }
        }
    }

    @Test
    void realOffsetRulesAcrossGapAndRepeat() throws Exception {
        var ny=ZoneId.of("America/New_York");
        var reference=LocalDate.of(2030,3,1);
        assertThatThrownBy(()->SchoolFacilityService.validateTime(date("2030-03-10T02:30:00-05:00"),
            date("2030-03-10T03:45:00-04:00"),ny,reference)).isInstanceOf(ResponseStatusException.class);
        SchoolFacilityService.validateTime(date("2030-03-10T01:45:00-05:00"),
            date("2030-03-10T03:00:00-04:00"),ny,reference);
        var autumn=LocalDate.of(2030,11,1);
        var firstOccurrence=date("2030-11-03T01:40:00-04:00");
        var secondOccurrence=date("2030-11-03T01:15:00-05:00");
        SchoolFacilityService.validateTime(firstOccurrence,secondOccurrence,ny,autumn);
        var stored=PrivateFacilityBooking.fromStored(id(9),firstOccurrence.withOffsetSameInstant(ZoneOffset.UTC),
            secondOccurrence.withOffsetSameInstant(ZoneOffset.UTC),-4*3600,-5*3600,ny.getId(),"BOOKED",0);
        var serialized=json.readTree(json.writeValueAsString(stored));
        assertThat(serialized.get("startsAt").asText()).isEqualTo("2030-11-03T01:40:00-04:00");
        assertThat(serialized.get("endsAt").asText()).isEqualTo("2030-11-03T01:15:00-05:00");
        assertThat(date(serialized.get("startsAt").asText()).toInstant()).isEqualTo(firstOccurrence.toInstant());
        assertThat(date(serialized.get("endsAt").asText()).toInstant()).isEqualTo(secondOccurrence.toInstant());
        assertThatThrownBy(()->SchoolFacilityService.validateTime(date("2030-11-03T01:40:00-05:00"),
            date("2030-11-03T01:15:00-04:00"),ny,autumn)).isInstanceOf(ResponseStatusException.class);
        SchoolFacilityService.validateTime(date("2030-11-03T23:30:00-05:00"),
            date("2030-11-04T00:00:00-05:00"),ny,autumn);
        assertThatThrownBy(()->SchoolFacilityService.validateTime(date("2030-11-03T23:30:00-05:00"),
            date("2030-11-04T00:15:00-05:00"),ny,autumn)).isInstanceOf(ResponseStatusException.class);
    }

    private static OffsetDateTime date(String value){return OffsetDateTime.parse(value);}
    private static String state(String state,long rev){return "{\"state\":\""+state+"\",\"expectedRevision\":"+rev+"}";}
    private static String revision(long number){return "{\"expectedRevision\":"+number+"}";}
    private static String booking(OffsetDateTime start,OffsetDateTime end,UUID operation) {
        return "{\"startsAt\":\""+start.format(INSTANT_INPUT)+"\",\"endsAt\":\""+end.format(INSTANT_INPUT)+"\",\"operationId\":\""+operation+"\"}";
    }
    private static String cancellation(String path,String id){return path+"/"+id+"/cancellation";}
    private static MockHttpServletRequestBuilder schedule(String path,LocalDate from,LocalDate to){
        return get(path).param("from",from.toString()).param("to",to.toString());
    }
    private static String other(String path){return path.replace(CEDAR.toString(),WILLOW.toString());}
    private List<Integer> concurrent(MockHttpServletRequestBuilder reqA,String a,String inputA,
        MockHttpServletRequestBuilder reqB,String b,String inputB)throws Exception {
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var task1=pool.submit(()->raced(reqA,a,inputA,ready,go));
            var task2=pool.submit(()->raced(reqB,b,inputB,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(task1.get(10,TimeUnit.SECONDS),task2.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder request,String actor,String input,CountDownLatch ready,CountDownLatch go)throws Exception {
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Race start timed out");
        return act(request,actor,input).andReturn().getResponse().getStatus();
    }
    private String create(String path,String actor,String input)throws Exception{
        return parse(act(post(path),actor,input).andExpect(status().isCreated()).andExpect(jsonPath("$.length()").value(2))).get("id").asText();
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static UUID id(long n){return new UUID(0xa660000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long countFacilityAudit()throws Exception {
        try(var c=db();var s=c.createStatement()) {
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+CEDAR+"',true)");
            try(var r=s.executeQuery("select count(*) from audit_event where school_id='"+CEDAR+"'")) {
                if(!r.next())throw new AssertionError("No audit count");return r.getLong(1);
            }
        }
    }
    private static LocalDate schoolDay()throws Exception {
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone '"+TZ+"')::date")) {
            if(!r.next())throw new AssertionError("No clock");return r.getObject(1,LocalDate.class);
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
