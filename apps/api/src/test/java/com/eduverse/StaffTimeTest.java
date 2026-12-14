package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StaffTimeTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffTimeTest {
    private static final UUID CEDAR=id(1),WILLOW=id(2),OFF=id(3),EDGE=id(4),RACE=id(5),WAIT=id(6),CLOCK=id(7);
    private static final UUID HISTORY=id(8);
    private static final String STAFF="staff-time-synth-operator",PEER="staff-time-synth-peer",LEAVE="staff-time-synth-leave";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt { @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic identities");};} }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(CEDAR,WILLOW,OFF,EDGE,RACE,WAIT,CLOCK,HISTORY)){
            execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','synthetic-staff-time-%s','Synthetic school','#123456','%s','en-IN',false)"
                .formatted(school,school.toString().substring(32),school.equals(EDGE)?"Etc/GMT+12":"Asia/Kolkata"));
            grant(school,STAFF,"staff_time.self",10);grant(school,PEER,"staff_time.self",11);
            grant(school,LEAVE,"leave.request",12);
            if(!school.equals(OFF))execute("insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','staff_time',true,1)"
                .formatted(school));
        }
        execute("insert into role_permission(school_id,role_id,permission) values('%s','%s','attendance.manage')".formatted(CEDAR,id(12)));
    }

    @Test
    void oneOwnClockedPairIsPrivateAndReplaysTheSameOperationWithoutAudit()throws Exception{
        var date=today(CEDAR);
        String path=day(CEDAR,date);
        var operation=id(21);
        var closing=id(22);
        act(get(base(OFF)+"/capabilities"),STAFF).andExpect(status().isForbidden());
        act(get(base(CEDAR)+"/capabilities"),LEAVE).andExpect(status().isForbidden()); // leave + learner-attendance are insufficient
        var response=act(get(base(CEDAR)+"/capabilities"),STAFF).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(response)).isEqualTo(json.readTree("""
             {"enabled":true,"schoolToday":"%s","timezone":"Asia/Kolkata"}
             """.formatted(date)));
        act(get(path),STAFF).andExpect(status().isNotFound());
        punch(path,"check-out",STAFF,operation).andExpect(status().isConflict());
        act(put(path+"/check-in").contentType(MediaType.APPLICATION_JSON).content("""
             {"operationId":"%s","location":"Fictional location","occurredAt":"2021-01-01T01:23:00Z"}
             """.formatted(operation)),STAFF).andExpect(status().isBadRequest());
        var first=body(punch(path,"check-in",STAFF,operation).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        assertThat(fieldNames(first)).containsExactlyInAnyOrder("id","operationId","day","action","occurredAt");
        assertThat(first.get("action").asText()).isEqualTo("CHECK_IN");
        assertThat(OffsetDateTime.parse(first.get("occurredAt").asText()).atZoneSameInstant(ZoneId.of("Asia/Kolkata")).toLocalDate())
            .isEqualTo(date);
        assertThat(body(punch(path,"check-in",STAFF,operation).andExpect(status().isOk()))).isEqualTo(first);
        punch(path,"check-out",STAFF,operation).andExpect(status().isConflict());
        punch(path,"check-in",STAFF,id(23)).andExpect(status().isConflict());
        act(get(path),PEER).andExpect(status().isNotFound());
        act(get(day(WILLOW,today(WILLOW))),STAFF).andExpect(status().isNotFound());
        act(get(path),LEAVE).andExpect(status().isForbidden());
        var opened=body(act(get(path),STAFF).andExpect(status().isOk()));
        assertThat(fieldNames(opened)).containsExactlyInAnyOrder("id","day","timezone","state","checkedInAt","checkedOutAt");
        assertThat(opened.get("state").asText()).isEqualTo("OPEN");
        assertThat(opened.get("checkedOutAt").isNull()).isTrue();
        var finish=body(punch(path,"check-out",STAFF,closing).andExpect(status().isCreated()));
        assertThat(finish.get("id")).isEqualTo(first.get("id"));
        assertThat(finish.get("action").asText()).isEqualTo("CHECK_OUT");
        assertThat(body(punch(path,"check-out",STAFF,closing).andExpect(status().isOk()))).isEqualTo(finish);
        assertThat(body(punch(path,"check-in",STAFF,operation).andExpect(status().isOk()))).isEqualTo(first);
        punch(path,"check-out",STAFF,id(23)).andExpect(status().isConflict());
        var closed=body(act(get(path),STAFF).andExpect(status().isOk()));
        assertThat(closed.get("checkedOutAt")).isEqualTo(finish.get("occurredAt"));
        assertThat(OffsetDateTime.parse(closed.get("checkedOutAt").asText()).isBefore(OffsetDateTime.parse(closed.get("checkedInAt").asText()))).isFalse();
        assertThat(closed.get("state").asText()).isEqualTo("CLOSED");
        assertThat(audits(CEDAR)).isEqualTo(2);
        assertThat(punches(CEDAR)).isEqualTo(2);
        assertThat(scalar("""
            select count(*) from audit_event a join school_staff_time_punch p
            on a.school_id=p.school_id and a.resource_id=p.day_id and a.occurred_at=p.occurred_at and
               a.action=case when p.action='CHECK_IN' then 'staff.time.checked-in' else 'staff.time.checked-out' end
            where a.school_id='%s'
            """.formatted(CEDAR))).isEqualTo(2);
        assertThat(scalar("select count(*) where has_table_privilege('edu_app','school_staff_time_punch','UPDATE,DELETE')")).isZero();
    }

    @Test
    void localRolloverMakesAnUnclosedDayHistoricalAndCannotRebindItsOperation()throws Exception{
        var day=today(EDGE);
        var operation=id(24);
        var previous=day(EDGE,day);
        punch(previous,"check-in",STAFF,operation).andExpect(status().isCreated());
        execute("update school set timezone='Pacific/Kiritimati' where id='%s'".formatted(EDGE));
        var later=today(EDGE);
        assertThat(later).isAfter(day);
        act(get(base(EDGE)+"/capabilities"),STAFF).andExpect(status().isOk())
            .andExpect(jsonPath("$.schoolToday").value(later.toString()));
        act(get(previous),STAFF).andExpect(status().isOk()).andExpect(jsonPath("$.timezone").value("Etc/GMT+12"))
            .andExpect(jsonPath("$.state").value("OPEN"));
        punch(previous,"check-in",STAFF,operation).andExpect(status().isConflict());
        punch(previous,"check-out",STAFF,id(25)).andExpect(status().isConflict());
        punch(day(EDGE,later),"check-in",STAFF,operation).andExpect(status().isConflict());
        punch(day(EDGE,later.plusDays(1)),"check-in",STAFF,id(26)).andExpect(status().isConflict());
        punch(day(EDGE,later),"check-in",STAFF,id(26)).andExpect(status().isCreated());
        var outside=later.minusDays(31);
        execute("""
            insert into school_staff_time_punch(school_id,staff_subject,school_day,day_id,timezone,action,operation_id,occurred_at)
            values('%s','%s','%s','%s','Pacific/Kiritimati','CHECK_IN','%s',
              (timestamp '%s 12:00:00' at time zone 'Pacific/Kiritimati'))
            """.formatted(EDGE,STAFF,outside,id(27),id(28),outside));
        act(get(day(EDGE,outside)),STAFF).andExpect(status().isNotFound());
        assertThat(audits(EDGE)).isEqualTo(2);
        assertThat(punches(EDGE)).isEqualTo(3);
    }

    @Test
    void concurrentExactAndChangedOperationsCannotCreateExtraPunches()throws Exception{
        var path=day(RACE,today(RACE));
        var op=id(31);
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            java.util.concurrent.Callable<org.springframework.mock.web.MockHttpServletResponse> in=()->{
                if(!go.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return punch(path,"check-in",STAFF,op).andReturn().getResponse();
            };
            var a=workers.submit(in);var b=workers.submit(in);go.countDown();
            var first=a.get(10,TimeUnit.SECONDS);var second=b.get(10,TimeUnit.SECONDS);
            assertThat(List.of(first.getStatus(),second.getStatus())).containsExactlyInAnyOrder(201,200);
            assertThat(json.readTree(first.getContentAsString())).isEqualTo(json.readTree(second.getContentAsString()));
            var done=new CountDownLatch(1);
            var out1=workers.submit(()->{
                if(!done.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return punch(path,"check-out",STAFF,id(32)).andReturn().getResponse().getStatus();
            });
            var out2=workers.submit(()->{
                if(!done.await(5,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate not released");
                return punch(path,"check-out",STAFF,id(33)).andReturn().getResponse().getStatus();
            });
            done.countDown();
            assertThat(List.of(out1.get(10,TimeUnit.SECONDS),out2.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        assertThat(audits(RACE)).isEqualTo(2);
        assertThat(punches(RACE)).isEqualTo(2);
    }

    @Test
    void sameCalendarDateInAnotherTimezoneAndClockInversionFailClosed()throws Exception{
        var path=day(CLOCK,today(CLOCK));
        punch(path,"check-in",STAFF,id(34)).andExpect(status().isCreated());
        execute("update school set timezone='Asia/Colombo' where id='%s'".formatted(CLOCK));
        punch(path,"check-out",STAFF,id(35)).andExpect(status().isConflict());
        act(get(path),STAFF).andExpect(status().isOk()).andExpect(jsonPath("$.timezone").value("Asia/Kolkata"))
            .andExpect(jsonPath("$.state").value("OPEN"));
        assertThat(audits(CLOCK)).isOne();
        // Dedicated synthetic peer: pick a zone that has at least twelve hours remaining today and inject a future same-day check-in.
        var timezone=clockSafeZone();
        execute("update school set timezone='%s' where id='%s'".formatted(timezone,CLOCK));
        var date=today(CLOCK);
        execute("""
            insert into school_staff_time_punch(school_id,staff_subject,school_day,day_id,timezone,action,operation_id,occurred_at)
            values('%s','%s','%s','%s','%s','CHECK_IN','%s',clock_timestamp()+interval '10 minutes')
            """.formatted(CLOCK,PEER,date,id(36),timezone,id(37)));
        punch(day(CLOCK,date),"check-out",PEER,id(38)).andExpect(status().isConflict());
        assertThat(audits(CLOCK)).isOne();
        assertThat(punches(CLOCK)).isEqualTo(2);
    }

    @Test
    void staffGrantRevokedDuringActorLockWaitDeniesBothPunchAndHistoricalRead()throws Exception{
        var date=today(WAIT);
        String path=day(WAIT,date);
        punch(path,"check-in",STAFF,id(39)).andExpect(status().isCreated());
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var lock=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                lock.setString(1,"eduverse:staff-time:"+WAIT+":"+STAFF);lock.executeQuery().close();
            }
            var waiting=worker.submit(()->punch(path,"check-out",STAFF,id(40)).andReturn().getResponse().getStatus());
            try{
                var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean found=false;
                while(System.nanoTime()<end&&!found){
                    found=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%staff_time_actor_lock%'
                        """)>0;
                    if(!found)Thread.sleep(15);
                }
                assertThat(found).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(WAIT,STAFF));
            }finally{blocker.commit();}
            assertThat(waiting.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        act(get(path),STAFF).andExpect(status().isForbidden());
        assertThat(punches(WAIT)).isOne();
        assertThat(audits(WAIT)).isOne();
    }

    @Test
    void recordedDaysListsOnlyOwnRecordedDatesInTheCurrentSchoolWindow()throws Exception{
        var zone=clockSafeZone();
        execute("update school set timezone='%s' where id='%s'".formatted(zone,HISTORY));
        var today=today(HISTORY);
        var current=today;
        var earliest=today.minusDays(30);
        var middle=today.minusDays(12);
        String path=base(HISTORY)+"/recorded-days";
        assertThat(body(act(get(path),STAFF).andExpect(status().isOk()))).isEqualTo(json.readTree("""
            {"schoolToday":"%s","days":[]}
            """.formatted(today)));
        seedHistoricalCheckIn(HISTORY,STAFF,current,zone,51);
        seedHistoricalCheckIn(HISTORY,STAFF,earliest,"America/New_York",53);
        seedHistoricalCheckIn(HISTORY,STAFF,earliest.minusDays(1),zone,55);
        seedHistoricalCheckIn(HISTORY,STAFF,current.plusDays(1),zone,57);
        seedHistoricalCheckIn(HISTORY,PEER,middle,zone,59);
        var beforePunches=punches(HISTORY);
        var beforeAudits=audits(HISTORY);

        assertThat(body(act(get(path),STAFF).andExpect(status().isOk())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(header().string("Cache-Control","no-store")))).isEqualTo(json.readTree("""
            {"schoolToday":"%s","days":["%s","%s"]}
            """.formatted(today,current,earliest)));
        assertThat(body(act(get(path),PEER).andExpect(status().isOk()))).isEqualTo(json.readTree("""
            {"schoolToday":"%s","days":["%s"]}
            """.formatted(today,middle)));
        act(get(day(HISTORY,earliest)),STAFF).andExpect(status().isOk())
            .andExpect(jsonPath("$.day").value(earliest.toString()))
            .andExpect(jsonPath("$.timezone").value("America/New_York"));
        act(get(day(HISTORY,earliest.minusDays(1))),STAFF).andExpect(status().isNotFound());
        act(get(base(WILLOW)+"/recorded-days"),STAFF).andExpect(status().isOk())
            .andExpect(jsonPath("$.days").isEmpty());
        act(get(base(OFF)+"/recorded-days"),STAFF).andExpect(status().isForbidden());
        act(get(path),LEAVE).andExpect(status().isForbidden());
        mvc.perform(get(path)).andExpect(status().isUnauthorized());

        execute("delete from membership_role where school_id='%s' and subject='%s'".formatted(HISTORY,STAFF));
        act(get(path),STAFF).andExpect(status().isForbidden()).andExpect(jsonPath("$.days").doesNotExist());
        assertThat(punches(HISTORY)).isEqualTo(beforePunches);
        assertThat(audits(HISTORY)).isEqualTo(beforeAudits);
    }

    private static void seedHistoricalCheckIn(UUID school,String actor,LocalDate day,String zone,int tail)throws Exception{
        execute("""
            insert into school_staff_time_punch(school_id,staff_subject,school_day,day_id,timezone,action,operation_id,occurred_at)
            values('%s','%s','%s','%s','%s','CHECK_IN','%s',(timestamp '%s 12:00:00' at time zone '%s'))
            """.formatted(school,actor,day,id(tail),zone,id(tail+1),day,zone));
    }

    private static List<String> fieldNames(JsonNode node){
        var fields=new java.util.ArrayList<String>();node.fieldNames().forEachRemaining(fields::add);return fields;
    }
    private JsonNode body(ResultActions pending)throws Exception{
        return json.readTree(pending.andReturn().getResponse().getContentAsString());
    }
    private ResultActions punch(String path,String action,String actor,UUID op)throws Exception{
        return act(put(path+"/"+action).contentType(MediaType.APPLICATION_JSON)
            .content("{\"operationId\":\""+op+"\"}"),actor);
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static LocalDate today(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone timezone)::date from school where id='"+school+"'")){
            if(!r.next())throw new AssertionError("Missing synthetic school");return r.getObject(1,LocalDate.class);
        }
    }
    private static String clockSafeZone()throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("""
            select case when (clock_timestamp() at time zone 'UTC')::time < time '12:00' then 'UTC' else 'Etc/GMT+12' end
            """)){r.next();return r.getString(1);}
    }
    private static String base(UUID school){return "/api/v1/schools/"+school+"/my-staff-time";}
    private static String day(UUID school,LocalDate day){return base(school)+"/days/"+day;}
    private static UUID id(int tail){return UUID.fromString("8ab00000-0000-0000-0000-%012x".formatted(tail));}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='%s' and action like 'staff.time.%%'".formatted(school));
    }
    private static long punches(UUID school)throws Exception{
        return scalar("select count(*) from school_staff_time_punch where school_id='%s'".formatted(school));
    }
    private static long scalar(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void grant(UUID school,String actor,String permission,int tail)throws Exception{
        UUID role=id(tail);
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic time role %s')".formatted(school,role,tail));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
}
