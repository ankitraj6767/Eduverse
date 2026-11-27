package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolEventRegistrationTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolEventRegistrationTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),YEAR=id(3),ROOM=id(4),OTHER_ROOM=id(5),A=id(10),B=id(11),C=id(12),
        EVENT=id(20),DRAFT=id(21),CLOSURE=id(22),FUTURE=id(23),SCHOOLWIDE=id(24);
    private static final String ROOT="/api/v1/schools/"+CEDAR, CAP=ROOT+"/calendar-event-registration/capabilities";
    private static final String A_USER="seats-synth-learner-a",B_USER="seats-synth-learner-b",C_USER="seats-synth-learner-c",
        GUARDIAN="seats-synth-current-guardian",LATE="seats-synth-late-guardian",
        READER="seats-synth-capacity-reader",EDITOR="seats-synth-capacity-editor",CALENDAR="seats-synth-calendar-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        try(var c=db();var s=c.createStatement()){
            try(var day=s.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                if(!day.next())throw new AssertionError("Clock not available");today=day.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)){
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+
                    "','synthetic-seats-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic event school','#123456','Pacific/Kiritimati','en-IN',false)");
                grant(s,school,READER,"event_registration.capacity.read");grant(s,school,EDITOR,"event_registration.capacity.manage");
                grant(s,school,CALENDAR,"calendar.manage");
                for(String actor:List.of(A_USER,B_USER,C_USER,GUARDIAN,LATE))
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
                s.execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values ('"+school+"','"+YEAR+
                    "','Synthetic school calendar','"+today.minusDays(30)+"','"+today.plusDays(120)+"')");
                s.execute("insert into academic_class(school_id,year_id,id,label,section) values ('"+school+"','"+YEAR+"','"+ROOM+
                    "','Synthetic group one','A'),('"+school+"','"+YEAR+"','"+OTHER_ROOM+"','Synthetic group two','B')");
                learner(s,school,A,A_USER,ROOM,1);learner(s,school,B,B_USER,ROOM,2);learner(s,school,C,C_USER,OTHER_ROOM,3);
            }
            for(UUID student:List.of(A,B)){
                s.execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+student+"','"+
                    GUARDIAN+"',clock_timestamp()-interval '2 days')");
            }
            event(s,EVENT,ROOM,"EVENT","PUBLISHED");event(s,DRAFT,ROOM,"EVENT","DRAFT");
            event(s,CLOSURE,ROOM,"CLOSURE","PUBLISHED");event(s,FUTURE,ROOM,"EVENT","PUBLISHED");event(s,SCHOOLWIDE,null,"EVENT","PUBLISHED");
        }
    }

    @Test
    void exactCalendarScopeDurableSeatsAndRealAtomicAdmission()throws Exception {
        mvc.perform(get(cap(EVENT))).andExpect(status().isUnauthorized());
        mvc.perform(get(CAP)).andExpect(status().isUnauthorized());
        act(get(CAP),A_USER,null).andExpect(status().isNotFound());
        act(get(cap(EVENT)),READER,null).andExpect(status().isForbidden());
        act(get(cap(EVENT)+"/context"),EDITOR,null).andExpect(status().isForbidden());
        act(get(member(EVENT)),A_USER,null).andExpect(status().isForbidden());
        for(UUID school:List.of(CEDAR,WILLOW))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+
            school+"','event_registration',true,1)");
        act(get(CAP),READER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canReadCapacity").value(true)).andExpect(jsonPath("$.canManageCapacity").value(false))
            .andExpect(jsonPath("$.canRegisterSelf").value(false)).andExpect(jsonPath("$.canReadLinkedChildren").value(false))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.length()").value(5));
        act(get(CAP),EDITOR,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadCapacity").value(false))
            .andExpect(jsonPath("$.canManageCapacity").value(true));
        act(get(CAP),A_USER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRegisterSelf").value(true))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(CAP),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRegisterSelf").value(false))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        act(get(CAP),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(CAP),"seats-synth-not-a-member",null).andExpect(status().isNotFound());
        act(get(cap(EVENT)),READER,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())).andExpect(jsonPath("$.capacity").value(nullValue()))
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.reserved").value(0));
        act(get(cap(EVENT)),EDITOR,null).andExpect(status().isForbidden());
        act(get(cap(EVENT)),CALENDAR,null).andExpect(status().isForbidden());
        act(get(cap(EVENT)+"/context"),EDITOR,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.eventId").value(EVENT.toString())).andExpect(jsonPath("$.title").value("Synthetic event"))
            .andExpect(jsonPath("$.startsOn").value(today.plusDays(5).toString())).andExpect(jsonPath("$.length()").value(3));
        act(get(cap(EVENT)+"/context"),READER,null).andExpect(status().isOk());
        act(get(cap(EVENT)+"/context"),CALENDAR,null).andExpect(status().isForbidden());
        act(get(cap(DRAFT)+"/context"),EDITOR,null).andExpect(status().isNotFound());
        act(get(cap(CLOSURE)+"/context"),EDITOR,null).andExpect(status().isNotFound());
        act(get(cap(EVENT).replace(CEDAR.toString(),WILLOW.toString())+"/context"),EDITOR,null).andExpect(status().isNotFound());
        act(get(member(EVENT)),A_USER,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.registration").value(nullValue()));
        act(get(member(SCHOOLWIDE)),C_USER,null).andExpect(status().isOk());
        act(get(member(EVENT)),C_USER,null).andExpect(status().isNotFound());
        act(get(member(EVENT)+"/children/"+C),GUARDIAN,null).andExpect(status().isNotFound());
        act(get(member(EVENT).replace(CEDAR.toString(),WILLOW.toString())),A_USER,null).andExpect(status().isNotFound());
        var initial=configuration(1,today.minusDays(1),today,true,0);
        act(put(cap(DRAFT)),EDITOR,initial).andExpect(status().isNotFound());
        act(put(cap(CLOSURE)),EDITOR,initial).andExpect(status().isNotFound());
        act(put(cap(EVENT)),READER,initial).andExpect(status().isForbidden());
        act(put(cap(EVENT)),EDITOR,configuration(1001,today,today,true,0)).andExpect(status().isBadRequest());
        act(put(cap(EVENT)),EDITOR,configuration(1,today.minusDays(90),today,true,0)).andExpect(status().isBadRequest());
        act(put(cap(EVENT)),EDITOR,configuration(1,today,today.plusDays(5),true,0)).andExpect(status().isBadRequest());
        act(put(cap(EVENT)),EDITOR,initial.replace("\"capacity\":1","\"capacity\":1.0")).andExpect(status().isBadRequest());
        act(put(cap(EVENT)),EDITOR,initial.replace("\"capacity\":1","\"capacity\":1,\"capacity\":1")).andExpect(status().isBadRequest());
        String original=calendarRow(EVENT);
        act(put(cap(EVENT)),EDITOR,initial).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.reserved").doesNotExist()).andExpect(jsonPath("$.length()").value(2));
        act(put(cap(EVENT)),EDITOR,initial).andExpect(status().isConflict());
        act(put(cap(FUTURE)),EDITOR,configuration(3,today.plusDays(1),today.plusDays(2),true,0)).andExpect(status().isOk());
        act(post(member(FUTURE)),A_USER,operation(UUID.randomUUID())).andExpect(status().isConflict());
        act(post(member(EVENT)),GUARDIAN,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        act(post(member(EVENT)),C_USER,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        act(post(member(EVENT)),A_USER,operation(UUID.randomUUID()).replace("}",",\"studentId\":\""+B+"\"}")).andExpect(status().isBadRequest());
        UUID opA=UUID.randomUUID(),opB=UUID.randomUUID();
        var result=race(post(member(EVENT)),A_USER,operation(opA),post(member(EVENT)),B_USER,operation(opB));
        assertThat(result).containsExactlyInAnyOrder(201,409);
        boolean alice=result.get(0)==201;String winner=alice?A_USER:B_USER,runner=alice?B_USER:A_USER;
        UUID winnerId=alice?A:B,runnerId=alice?B:A,winnerOp=alice?opA:opB;
        String first=idOf(act(post(member(EVENT)),winner,operation(winnerOp)).andExpect(status().isOk()));
        act(post(member(EVENT)),runner,operation(winnerOp)).andExpect(status().isConflict());
        act(post(member(EVENT)),winner,operation(UUID.randomUUID())).andExpect(status().isConflict());
        act(get(cap(EVENT)),READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.reserved").value(1))
            .andExpect(jsonPath("$.capacity").value(1)).andExpect(jsonPath("$.studentId").doesNotExist());
        JsonNode child=parse(act(get(member(EVENT)+"/children/"+winnerId),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.registration.id").value(first)).andExpect(jsonPath("$.canRegister").value(false)).andExpect(jsonPath("$.canCancel").value(false)));
        var keys=new ArrayList<String>();child.get("registration").fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","state","revision");
        assertThat(child.toString()).doesNotContain("studentId","reserved",winner,winnerId.toString(),winnerOp.toString());
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+winnerId+"','"+LATE+"',clock_timestamp())");
        act(get(member(EVENT)+"/children/"+winnerId),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.registration").value(nullValue()));
        act(get(CAP),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        execute("update guardian_relationship set revoked_at=clock_timestamp() where school_id='"+CEDAR+"' and subject='"+LATE+"'");
        act(get(CAP),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(put(cancellation(EVENT,first)),GUARDIAN,rev(0)).andExpect(status().isNotFound());
        act(put(cancellation(EVENT,first)),runner,rev(0)).andExpect(status().isNotFound());

        // Temporary class movement and identity deactivation restrict access but
        // never silently free the seat or disclose its holder from a family route.
        execute("update student_placement set class_id='"+OTHER_ROOM+"' where school_id='"+CEDAR+"' and student_id='"+winnerId+"'");
        act(get(member(EVENT)),winner,null).andExpect(status().isNotFound());
        act(post(member(EVENT)),runner,operation(UUID.randomUUID())).andExpect(status().isConflict());
        execute("update student_placement set class_id='"+ROOM+"' where school_id='"+CEDAR+"' and student_id='"+winnerId+"'");
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+winner+"'");
        act(get(member(EVENT)),winner,null).andExpect(status().isNotFound());
        act(get(CAP),winner,null).andExpect(status().isNotFound());
        act(put(cancellation(EVENT,first)),winner,rev(0)).andExpect(status().isNotFound());
        act(get(cap(EVENT)),READER,null).andExpect(jsonPath("$.reserved").value(1));
        execute("update school_membership set active=true where school_id='"+CEDAR+"' and subject='"+winner+"'");
        act(put(cancellation(EVENT,first)),winner,rev(1)).andExpect(status().isConflict());
        act(put(cancellation(EVENT,first)),winner,rev(0)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        act(put(cancellation(EVENT,first)),winner,rev(0)).andExpect(status().isConflict());
        act(post(member(EVENT)),winner,operation(winnerOp)).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first));
        String runnerSeat=idOf(act(post(member(EVENT)),runner,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        act(put(cap(EVENT)),EDITOR,configuration(2,today.minusDays(1),today,true,1)).andExpect(status().isOk());
        String replacement=idOf(act(post(member(EVENT)),winner,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        assertThat(replacement).isNotEqualTo(first);
        act(get(member(EVENT)),winner,null).andExpect(jsonPath("$.registration.id").value(replacement));
        act(put(cap(EVENT)),EDITOR,configuration(1,today.minusDays(1),today,true,2)).andExpect(status().isConflict());
        act(put(cap(EVENT)),EDITOR,configuration(2,today.minusDays(1),today,false,2)).andExpect(status().isOk());
        act(get(cap(EVENT)),READER,null).andExpect(jsonPath("$.reserved").value(2)).andExpect(jsonPath("$.enabled").value(false));
        act(put(cancellation(EVENT,runnerSeat)),runner,rev(0)).andExpect(status().isOk());
        assertThat(calendarRow(EVENT)).isEqualTo(original);

        act(put(cap(SCHOOLWIDE)),EDITOR,configuration(2,today.minusDays(1),today,true,0)).andExpect(status().isOk());
        act(post(member(SCHOOLWIDE)),A_USER,operation(UUID.randomUUID())).andExpect(status().isCreated());
        var capacityRace=race(post(member(SCHOOLWIDE)),B_USER,operation(UUID.randomUUID()),
            put(cap(SCHOOLWIDE)),EDITOR,configuration(1,today.minusDays(1),today,true,1));
        if(capacityRace.get(0)==201)assertThat(capacityRace).containsExactly(201,409);
        else assertThat(capacityRace).containsExactly(409,200);
        var consistent=parse(act(get(cap(SCHOOLWIDE)),READER,null).andExpect(status().isOk()));
        assertThat(consistent.get("reserved").asInt()).isEqualTo(consistent.get("capacity").asInt());

        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and action='calendar.registration.created'"+
            " and resource_id='"+first+"'")).isEqualTo(1);

        // V40 owns publication and its cancellation hides enrollment, without rewriting either ledger.
        act(put(ROOT+"/calendar-events/"+EVENT+"/state"),CALENDAR,"{\"state\":\"CANCELLED\",\"expectedRevision\":1}").andExpect(status().isOk());
        act(get(cap(EVENT)),READER,null).andExpect(status().isNotFound());
        act(get(cap(EVENT)+"/context"),EDITOR,null).andExpect(status().isNotFound());
        act(get(member(EVENT)),winner,null).andExpect(status().isNotFound());
        act(post(member(EVENT)),winner,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        assertThat(count("select count(*) from school_event_registration_seat where school_id='"+CEDAR+"' and event_id='"+EVENT+
            "' and id='"+replacement+"' and state='REGISTERED'")).isOne();
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+CEDAR+"','calendar',false,1)");
        act(get(member(FUTURE)),A_USER,null).andExpect(status().isForbidden());
        act(get(CAP),A_USER,null).andExpect(status().isNotFound());
        act(get(cap(FUTURE)+"/context"),EDITOR,null).andExpect(status().isForbidden());
    }

    private static String cap(UUID e){return ROOT+"/calendar-events/"+e+"/registration-capacity";}
    private static String member(UUID e){return ROOT+"/my-calendar/events/"+e+"/registration";}
    private static String cancellation(UUID e,String id){return member(e)+"/"+id+"/cancellation";}
    private static String operation(UUID op){return "{\"operationId\":\""+op+"\"}";}
    private static String rev(int value){return "{\"expectedRevision\":"+value+"}";}
    private static String configuration(int capacity,LocalDate start,LocalDate end,boolean enabled,long revision){
        return "{\"capacity\":"+capacity+",\"opensOn\":\""+start+"\",\"closesOn\":\""+end+"\",\"enabled\":"+enabled+
            ",\"expectedRevision\":"+revision+"}";
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private String idOf(ResultActions result)throws Exception{return parse(result).get("id").asText();}
    private List<Integer> race(MockHttpServletRequestBuilder one,String a,String body,MockHttpServletRequestBuilder two,String b,String input)throws Exception{
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var x=pool.submit(()->raced(one,a,body,ready,go));var y=pool.submit(()->raced(two,b,input,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            return List.of(x.get(10,TimeUnit.SECONDS),y.get(10,TimeUnit.SECONDS));
        }
    }
    private int raced(MockHttpServletRequestBuilder req,String actor,String body,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Race timeout");
        return act(req,actor,body).andReturn().getResponse().getStatus();
    }
    private static UUID id(long n){return new UUID(0xa690000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){if(!r.next())throw new AssertionError("Missing count");return r.getLong(1);}
    }
    private static String calendarRow(UUID event)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select to_jsonb(e)::text from school_calendar_event e where school_id='"+CEDAR+
            "' and id='"+event+"'")){if(!r.next())throw new AssertionError("Missing event");return r.getString(1);}
    }
    private void event(java.sql.Statement s,UUID event,UUID room,String kind,String state)throws Exception{
        s.execute("insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values ('"+
            CEDAR+"','"+event+"','"+YEAR+"',"+(room==null?"null":"'"+room+"'")+",'Synthetic event','"+kind+"','"+today.plusDays(5)+
            "','"+today.plusDays(5)+"','"+state+"',"+(state.equals("DRAFT")?0:1)+")");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
    private static void learner(java.sql.Statement s,UUID school,UUID student,String actor,UUID cls,int n)throws Exception{
        s.execute("insert into student(school_id,id,student_number,display_name) values ('"+school+"','"+student+"','SEATS-SYNTH-"+n+"','Synthetic learner')");
        s.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+school+"','"+YEAR+"','"+student+"','"+cls+"')");
        s.execute("insert into student_account(school_id,student_id,subject,linked_at) values ('"+school+"','"+student+"','"+actor+"',clock_timestamp()-interval '2 days')");
    }
}
