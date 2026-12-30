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
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffCalendarEventCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffCalendarEventCreateAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),DRAFT=id(3),PUBLISHED=id(4),CANCELLED=id(5),UNKNOWN=id(6),REGISTERED_EVENT=id(7),STUDENT=id(8),SEAT=id(9),OPERATION=id(10);
    static final String MANAGER="synthetic-calendar-create-manager",READER="synthetic-calendar-create-reader",
        DUAL="synthetic-calendar-create-dual",MEMBER="synthetic-calendar-create-member",PEER="synthetic-calendar-create-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic calendar create identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID readerRole,UUID dualRole,String manager){
        String list(){return "/api/v1/schools/"+school+"/calendar-events";}
        String path(UUID event){return list()+"/"+event;}
    }

    @Test void existingSchoolwideAndClassEventCreateOnlyDraftAndLeaveRegistrationAndClosureBehaviorIntact()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var peerBefore=stored(peer);var registered=registration(f);
        for(boolean schoolwide:List.of(true,false)){
            var response=create(f,MANAGER,YEAR,schoolwide?null:CLASS,"EVENT","2032-08-01","2032-08-02").andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.state").value("DRAFT"))
                .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.kind").value("EVENT"))
                .andExpect(jsonPath("$.title").value("Synthetic private new event")).andReturn().getResponse();
            UUID item=UUID.fromString(json.readTree(response.getContentAsString()).path("id").asText());
            assertThat(item.version()).isEqualTo(4);
            if(!schoolwide){
                var receipt=privateEventEnvelope(response);
                assertClassDraft(receipt,item);
                var beforeRead=stored(f);
                var beforeRegistration=registration(f);
                var point=mvc.perform(get(f.path(item)).with(auth(MANAGER)).accept("application/json"))
                    .andExpect(status().isOk()).andReturn().getResponse();
                var observed=privateEventEnvelope(point);
                assertClassDraft(observed,item);
                assertThat(observed).isEqualTo(receipt);
                assertThat(stored(f)).isEqualTo(beforeRead);
                assertThat(registration(f)).isEqualTo(beforeRegistration);
                assertThat(stored(peer)).isEqualTo(peerBefore);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and id=? and year_id=? and state='DRAFT' and revision=0 and event_kind='EVENT' and (class_id is not distinct from cast(? as uuid)) and title='Synthetic private new event' and starts_on=date '2032-08-01' and ends_on=date '2032-08-02'",f.school(),item,YEAR,schoolwide?null:CLASS)).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_calendar_event where school_id=?",f.school())).isEqualTo(schoolwide?5:6);
                assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and event_kind='CLOSURE'",f.school())).isEqualTo(1);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(schoolwide?1:2);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=?",f.school(),item)).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_event_registration_seat where school_id=? and event_id=?",f.school(),item)).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='calendar.event.created' and actor_subject=?",f.school(),item,MANAGER)).isEqualTo(1);
                assertThat(count(c,"select count(*) from school_event_seat_config where school_id=? and event_id=?",f.school(),item)).isZero();
            }
        }
        // Legacy closure draft creation remains the original shared native
        // write path; no event-only authority code changes its result.
        create(f,MANAGER,YEAR,CLASS,"CLOSURE","2032-08-01","2032-08-01").andExpect(status().isCreated())
            .andExpect(jsonPath("$.kind").value("CLOSURE")).andExpect(jsonPath("$.state").value("DRAFT"))
            .andExpect(jsonPath("$.revision").value(0));
        var before=stored(f);
        create(f,READER,YEAR,CLASS,"EVENT","2032-08-01","2032-08-02").andExpect(status().isForbidden());
        create(peer,MANAGER,YEAR,CLASS,"EVENT","2032-08-01","2032-08-02").andExpect(status().isForbidden());
        create(f,MANAGER,UNKNOWN,CLASS,"EVENT","2032-08-01","2032-08-02").andExpect(status().isNotFound());
        create(f,MANAGER,YEAR,UNKNOWN,"EVENT","2032-08-01","2032-08-02").andExpect(status().isNotFound());
        create(f,MANAGER,YEAR,CLASS,"EVENT","2033-01-01","2033-01-02").andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(registration(f)).isEqualTo(registered);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void authorizedSchoolwideOrdinaryEventPublishesOneExactDraftRevision()throws Exception{
        var f=fixture(MANAGER);var registered=registration(f);
        var created=create(f,MANAGER,YEAR,null,"EVENT","2032-08-01","2032-08-02")
            .andExpect(status().isCreated()).andReturn().getResponse();
        var draft=privateEventEnvelope(created);
        assertThat(draft.isObject()).isTrue();
        assertThat(draft.size()).isEqualTo(12);
        UUID item=UUID.fromString(draft.path("id").textValue());
        assertThat(item.version()).isEqualTo(4);
        assertThat(draft.path("yearId").textValue()).isEqualTo(YEAR.toString());
        assertThat(draft.path("classId").isNull()).isTrue();
        assertThat(draft.path("title").textValue()).isEqualTo("Synthetic private new event");
        assertThat(draft.path("kind").textValue()).isEqualTo("EVENT");
        assertThat(draft.path("startsOn").textValue()).isEqualTo("2032-08-01");
        assertThat(draft.path("endsOn").textValue()).isEqualTo("2032-08-02");
        assertThat(draft.path("state").textValue()).isEqualTo("DRAFT");
        assertThat(draft.path("revision").isIntegralNumber()).isTrue();
        assertThat(draft.path("revision").longValue()).isZero();
        assertThat(draft.path("yearLabel").textValue()).isEqualTo("Synthetic year");
        assertThat(draft.path("classLabel").isNull()).isTrue();
        assertThat(draft.path("section").isNull()).isTrue();
        var beforeRead=stored(f);
        var observed=privateEventEnvelope(mvc.perform(get(f.path(item)).with(auth(MANAGER)).accept("application/json"))
            .andExpect(status().isOk()).andReturn().getResponse());
        assertThat(observed).isEqualTo(draft);
        assertThat(stored(f)).isEqualTo(beforeRead);
        var published=privateEventEnvelope(mvc.perform(put(f.path(item)+"/state").with(auth(MANAGER))
            .contentType("application/json").accept("application/json")
            .content(json.writeValueAsString(java.util.Map.of("state","PUBLISHED","expectedRevision",0))))
            .andExpect(status().isOk()).andReturn().getResponse());
        var expected=(com.fasterxml.jackson.databind.node.ObjectNode)draft.deepCopy();
        expected.put("state","PUBLISHED");expected.put("revision",1);
        assertThat(published).isEqualTo(expected);
        var publishedStored=stored(f);
        assertThat(privateEventEnvelope(mvc.perform(get(f.path(item)).with(auth(MANAGER)).accept("application/json"))
            .andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(expected);
        assertThat(stored(f)).isEqualTo(publishedStored);
        assertThat(registration(f)).isEqualTo(registered);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and id=? and year_id=? and class_id is null and state='PUBLISHED' and revision=1 and event_kind='EVENT' and title='Synthetic private new event' and starts_on=date '2032-08-01' and ends_on=date '2032-08-02'",f.school(),item,YEAR)).isEqualTo(1);
            assertThat(count(c,"select count(*) from school_calendar_event where school_id=?",f.school())).isEqualTo(5);
            assertThat(count(c,"select count(*) from school_calendar_event where school_id=? and event_kind='CLOSURE'",f.school())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=?",f.school(),item)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='calendar.event.published' and actor_subject=?",f.school(),item,MANAGER)).isEqualTo(1);
        }
    }

    @Test void actualYearClassAndEventInsertWaitReproveCurrentManageBeforeErrorOrAfterInsert()throws Exception{
        for(String gate:List.of("year","class","insert")){
            var f=fixture(MANAGER);var before=stored(f);var seats=registration(f);
            String relation=switch(gate){case "year"->"academic_year";case "class"->"academic_class";default->"school_calendar_event";};
            String marker=gate.equals("insert")?"%insert into school_calendar_event%":"%from "+relation+"%";
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var pending=pool.submit(()->create(f,MANAGER,gate.equals("year")?UNKNOWN:YEAR,gate.equals("class")?UNKNOWN:CLASS,
                    "EVENT","2032-08-01","2032-08-02").andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.manage'",f.school(),f.managerRole());}
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(registration(f)).isEqualTo(seats);
        }
    }

    @Test void actualAuditInsertWaitLateManageMemberModuleOrActiveSchoolLossRollsBackOrdinaryDraft()throws Exception{
        for(String loss:List.of("manage","member","module","disabled")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);var seats=registration(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,MANAGER,YEAR,loss.equals("manage")?null:CLASS,
                    "EVENT","2032-08-01","2032-08-02").andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(loss){
                            case "manage" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.manage'",f.school(),f.managerRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "module" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='calendar'",f.school());
                            case "disabled" -> exec(c,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(registration(f)).isEqualTo(seats);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private void assertClassDraft(com.fasterxml.jackson.databind.JsonNode body,UUID item){
        assertThat(body.isObject()).isTrue();
        assertThat(body.size()).isEqualTo(12);
        assertThat(body.path("id").isTextual()).isTrue();
        assertThat(body.path("id").textValue()).isEqualTo(item.toString());
        assertThat(body.path("yearId").textValue()).isEqualTo(YEAR.toString());
        assertThat(body.path("classId").textValue()).isEqualTo(CLASS.toString());
        assertThat(body.path("title").textValue()).isEqualTo("Synthetic private new event");
        assertThat(body.path("kind").textValue()).isEqualTo("EVENT");
        assertThat(body.path("startsOn").textValue()).isEqualTo("2032-08-01");
        assertThat(body.path("endsOn").textValue()).isEqualTo("2032-08-02");
        assertThat(body.path("state").textValue()).isEqualTo("DRAFT");
        assertThat(body.path("revision").isIntegralNumber()).isTrue();
        assertThat(body.path("revision").longValue()).isZero();
        assertThat(body.path("yearLabel").textValue()).isEqualTo("Synthetic year");
        assertThat(body.path("classLabel").textValue()).isEqualTo("Synthetic class");
        assertThat(body.path("section").textValue()).isEqualTo("A");
    }

    private com.fasterxml.jackson.databind.JsonNode privateEventEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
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

    private ResultActions create(Fixture f,String actor,UUID year,UUID cls,String kind,String from,String to)throws Exception{
        var input=new java.util.LinkedHashMap<String,Object>();
        input.put("yearId",year);input.put("classId",cls);input.put("title","  Synthetic private new event  ");
        input.put("kind",kind);input.put("startsOn",from);input.put("endsOn",to);
        return mvc.perform(post(f.list()).with(auth(actor)).contentType("application/json").content(json.writeValueAsString(input)));
    }
    private static List<String> registration(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("school_event_seat_config","school_event_registration_seat")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected calendar event create wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic calendar create','#164E63','UTC','en-IN',false)",school,"synth-calendar-create-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'calendar',true,1)",school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'event_registration',true,1)",school);
            UUID mr=grant(c,school,manager,"calendar.manage");UUID rr=grant(c,school,READER,"calendar.read");
            UUID dr=grant(c,school,DUAL,"calendar.manage","calendar.read");grant(c,school,MEMBER,"academics.read");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic private draft','EVENT',date '2032-11-01',date '2032-11-02','DRAFT',0)",school,DRAFT,YEAR,CLASS);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,'Synthetic published closure','CLOSURE',date '2032-01-01',date '2032-01-01','PUBLISHED',1)",school,PUBLISHED,YEAR);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic cancelled event','EVENT',date '2032-07-01',date '2032-07-01','CANCELLED',2)",school,CANCELLED,YEAR,CLASS);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic registered event','EVENT',date '2032-06-15',date '2032-06-15','PUBLISHED',1)",school,REGISTERED_EVENT,YEAR,CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-CALENDAR-STATE','Synthetic learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            exec(c,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,timestamptz '2032-05-01 00:00:00+00')",school,STUDENT,MEMBER);
            exec(c,"insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision) values (?,?,10,date '2032-06-01',date '2032-06-14',true,1)",school,REGISTERED_EVENT);
            exec(c,"insert into school_event_registration_seat(school_id,event_id,id,student_id,actor_subject,linked_at,operation_id,registered_at) values (?,?,?,?,?,timestamptz '2032-05-01 00:00:00+00',?,timestamptz '2032-06-07 00:00:00+00')",school,REGISTERED_EVENT,SEAT,STUDENT,MEMBER,OPERATION);
            c.commit();return new Fixture(school,mr,rr,dr,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("school_calendar_event","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1730000-0000-4000-8000-%012d".formatted(n));}
}
