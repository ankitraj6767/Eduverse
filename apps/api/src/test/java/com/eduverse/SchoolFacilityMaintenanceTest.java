package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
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

import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolFacilityMaintenanceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolFacilityMaintenanceTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2), CATEGORY=id(3), ROOM=id(4), RETIRED=id(5), OTHER_CAT=id(6), UNAVAILABLE=id(7);
    private static final String ROOT="/api/v1/schools/"+CEDAR+"/facilities";
    private static final String FACILITY=ROOT+"/categories/"+CATEGORY+"/items/"+ROOM;
    private static final String MINE=FACILITY+"/maintenance/my-requests", QUEUE=FACILITY+"/maintenance/requests";
    private static final String CAP=ROOT+"/maintenance/capabilities";
    private static final String REPORT="maintenance-synth-operator", PEER="maintenance-synth-other", READ="maintenance-synth-reader",
        MANAGE="maintenance-synth-triage", BOOK="maintenance-synth-booker", SCHEDULE="maintenance-synth-schedule",
        CAT="maintenance-synth-catalog-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate tomorrow;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var sql=c.createStatement()){
            try(var day=sql.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date+1")){
                if(!day.next())throw new AssertionError("Missing school clock");tomorrow=day.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)){
                sql.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-maintenance-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic facilities','#123456','Pacific/Kiritimati','en-IN',false)");
                grant(sql,school,REPORT,"facilities.maintenance.report");grant(sql,school,PEER,"facilities.maintenance.report");
                grant(sql,school,READ,"facilities.maintenance.read");grant(sql,school,MANAGE,"facilities.maintenance.manage");
                grant(sql,school,BOOK,"facilities.reservations.book");grant(sql,school,SCHEDULE,"facilities.reservations.read");
                grant(sql,school,CAT,"facilities.catalog.manage");
            }
            sql.execute("insert into school_facility_category(school_id,id,code,label) values ('"+CEDAR+"','"+CATEGORY+
                "','LAB','Synthetic laboratory'),('"+CEDAR+"','"+OTHER_CAT+"','SPORT','Synthetic sport')");
            sql.execute("insert into school_facility(school_id,category_id,id,code,label,capacity,state) values ('"+CEDAR+"','"+CATEGORY+
                "','"+ROOM+"','LAB-1','Synthetic lab one',32,'AVAILABLE'),('"+CEDAR+"','"+CATEGORY+"','"+RETIRED+
                "','LAB-OLD','Synthetic closed lab',20,'RETIRED'),('"+CEDAR+"','"+CATEGORY+"','"+UNAVAILABLE+
                "','LAB-DOWN','Synthetic unavailable lab',24,'UNAVAILABLE')");
        }
    }
    @Test
    void grantsReviewedTransitionsReplayAndBookingRemainIndependent()throws Exception{
        mvc.perform(get(CAP)).andExpect(status().isUnauthorized());
        act(get(CAP),REPORT,null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+
            "','facilities',true,1)");
        act(get(CAP),BOOK,null).andExpect(status().isForbidden());
        act(get(CAP),CAT,null).andExpect(status().isForbidden());
        act(get(CAP),REPORT,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canReport").value(true)).andExpect(jsonPath("$.canRead").value(false))
            .andExpect(jsonPath("$.canManage").value(false)).andExpect(jsonPath("$.length()").value(3));
        act(get(CAP),MANAGE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReport").value(false))
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canManage").value(true));
        act(get(CAP),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRead").value(true));
        var slots=FACILITY+"/reservations";
        String bookingPayload=slot("10:00","11:00");
        String booking=identifier(act(post(slots),BOOK,bookingPayload).andExpect(status().isCreated()));
        var snapshot=bookingRow(booking);
        act(get(QUEUE),REPORT,null).andExpect(status().isForbidden());
        act(get(QUEUE),MANAGE,null).andExpect(status().isForbidden());
        act(get(MINE),READ,null).andExpect(status().isForbidden());
        act(get(MINE).param("limit","101"),REPORT,null).andExpect(status().isBadRequest());
        UUID op=UUID.randomUUID();
        String input=report("LIGHTING"," Ceiling light flickers ",op);
        act(post(MINE),READ,input).andExpect(status().isForbidden());
        act(post(MINE.replace(CEDAR.toString(),WILLOW.toString())),REPORT,input).andExpect(status().isNotFound());
        act(post(MINE.replace(CATEGORY.toString(),OTHER_CAT.toString())),REPORT,input).andExpect(status().isNotFound());
        act(post(MINE.replace(ROOM.toString(),RETIRED.toString())),REPORT,input).andExpect(status().isConflict());
        for(String bad:List.of(report("STUDENT","Invalid issue type",op),report("EQUIPMENT","a".repeat(121),op),
            report("EQUIPMENT","Two\\nlines",op),report("PLUMBING","Hidden\\u200bformat",op),
            input.replace("}",",\"reporterId\":\"synthetic\"}"),input.replace("}",",\"summary\":\"Duplicate\"}"))) {
            act(post(MINE),REPORT,bad).andExpect(status().isBadRequest());
        }
        String request=identifier(act(post(MINE),REPORT,input).andExpect(status().isCreated())
            .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.summary").doesNotExist()));
        act(post(MINE),REPORT,report("LIGHTING","Ceiling light flickers",op)).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(request));
        act(post(MINE),PEER,input).andExpect(status().isConflict());
        act(post(MINE),REPORT,report("LIGHTING","Changed issue",op)).andExpect(status().isConflict());
        act(get(MINE),PEER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(MINE+"/"+request),PEER,null).andExpect(status().isNotFound());
        act(put(MINE+"/"+request+"/cancellation"),PEER,rev(0)).andExpect(status().isNotFound());
        act(get(QUEUE+"/"+request),MANAGE,null).andExpect(status().isForbidden());
        var exposed=json.readTree(act(get(QUEUE+"/"+request),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.summary").value("Ceiling light flickers")).andReturn().getResponse().getContentAsString());
        var projection=new ArrayList<String>();exposed.fieldNames().forEachRemaining(projection::add);
        assertThat(projection).containsExactlyInAnyOrder("id","kind","summary","state","revision","reportedAt","changedAt");
        assertThat(exposed.toString()).doesNotContain(REPORT,op.toString(),MANAGE);
        var state=QUEUE+"/"+request+"/state";
        act(put(state),READ,transition("TRIAGED",0)).andExpect(status().isForbidden());
        act(put(state),MANAGE,transition("CANCELLED",0)).andExpect(status().isBadRequest());
        act(put(state),MANAGE,transition("RESOLVED",0)).andExpect(status().isConflict());
        act(put(state),MANAGE,transition("TRIAGED",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("TRIAGED")).andExpect(jsonPath("$.length()").value(3));
        act(put(MINE+"/"+request+"/cancellation"),REPORT,rev(1)).andExpect(status().isConflict());
        act(put(state),MANAGE,transition("IN_PROGRESS",0)).andExpect(status().isConflict());
        act(put(state),MANAGE,transition("IN_PROGRESS",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        act(put(state),MANAGE,transition("RESOLVED",2)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        act(put(state),MANAGE,transition("TRIAGED",3)).andExpect(status().isConflict());
        act(post(MINE),REPORT,input).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("OPEN"))
            .andExpect(jsonPath("$.revision").value(0));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+request+"' and target_resource_id='"+ROOM+"'")).isEqualTo(4);

        UUID newOp=UUID.randomUUID();String raceInput=report("PLUMBING","Synthetic tap does not close",newOp);
        var statuses=race(post(MINE),REPORT,raceInput,post(MINE),REPORT,raceInput);
        assertThat(statuses).containsExactlyInAnyOrder(201,200);
        String raced=identifier(act(post(MINE),REPORT,raceInput).andExpect(status().isOk()));
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+raced+"'")).isEqualTo(1);
        assertThat(race(put(QUEUE+"/"+raced+"/state"),MANAGE,transition("TRIAGED",0),
            put(MINE+"/"+raced+"/cancellation"),REPORT,rev(0))).containsExactlyInAnyOrder(200,409);
        String first=identifierOfList(act(get(QUEUE).param("limit","1"),READ,null).andExpect(status().isOk()));
        act(get(QUEUE).param("after",first),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(first.equals(request)?raced:request));
        act(get(slots).param("from",tomorrow.toString()).param("to",tomorrow.toString()),SCHEDULE,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(booking)).andExpect(jsonPath("$[0].state").value("BOOKED"));
        assertThat(bookingRow(booking)).isEqualTo(snapshot);
        act(post(slots),BOOK,slot("11:00","12:00")).andExpect(status().isCreated());
        String closedFacility=FACILITY.replace(ROOM.toString(),UNAVAILABLE.toString());
        String closedMine=closedFacility+"/maintenance/my-requests";
        String oldReport=identifier(act(post(closedMine),REPORT,report("HVAC","Synthetic filter needs service",UUID.randomUUID()))
            .andExpect(status().isCreated()));
        act(put(closedFacility+"/state"),CAT,transition("RETIRED",0)).andExpect(status().isOk());
        act(get(closedMine+"/"+oldReport),REPORT,null).andExpect(status().isOk());
        act(put(closedFacility+"/maintenance/requests/"+oldReport+"/state"),MANAGE,transition("DECLINED",0))
            .andExpect(status().isOk()).andExpect(jsonPath("$.state").value("DECLINED"));
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+MANAGE+"'");
        act(get(CAP),MANAGE,null).andExpect(status().isForbidden());
        act(put(QUEUE+"/"+raced+"/state"),MANAGE,transition("DECLINED",1)).andExpect(status().isForbidden());
    }

    private List<Integer> race(MockHttpServletRequestBuilder a,String who,String body,MockHttpServletRequestBuilder b,String other,String payload)throws Exception {
        var entered=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var x=pool.submit(()->compete(a,who,body,entered,go));var y=pool.submit(()->compete(b,other,payload,entered,go));
            assertThat(entered.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(x.get(10,TimeUnit.SECONDS),y.get(10,TimeUnit.SECONDS));
        }
    }
    private int compete(MockHttpServletRequestBuilder req,String who,String body,CountDownLatch entered,CountDownLatch go)throws Exception{
        entered.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Start timeout");
        return act(req,who,body).andReturn().getResponse().getStatus();
    }
    private String identifier(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString()).get("id").asText();}
    private String identifierOfList(ResultActions r)throws Exception{return json.readTree(r.andReturn().getResponse().getContentAsString()).get(0).get("id").asText();}
    private ResultActions act(MockHttpServletRequestBuilder r,String actor,String body)throws Exception{
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(actor))));
    }
    private String slot(String start,String end) {
        return """
            {"startsAt":"%sT%s:00+14:00","endsAt":"%sT%s:00+14:00","operationId":"%s"}
            """.formatted(tomorrow,start,tomorrow,end,UUID.randomUUID());
    }
    private static String report(String kind,String summary,UUID op){return "{\"kind\":\""+kind+"\",\"summary\":\""+summary+"\",\"operationId\":\""+op+"\"}";}
    private static String rev(long revision){return "{\"expectedRevision\":"+revision+"}";}
    private static String transition(String state,long revision){return "{\"state\":\""+state+"\",\"expectedRevision\":"+revision+"}";}
    private static UUID id(long n){return new UUID(0xa680000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("Count missing");return r.getLong(1);}
    }
    private static String bookingRow(String booking)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select to_jsonb(r)::text from school_facility_reservation r where school_id='"+CEDAR+
            "' and facility_id='"+ROOM+"' and id='"+booking+"'")){if(!r.next())throw new AssertionError("Booking absent");return r.getString(1);}
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
