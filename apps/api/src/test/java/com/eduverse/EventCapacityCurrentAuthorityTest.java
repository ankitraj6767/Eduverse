package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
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
@Import(EventCapacityCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class EventCapacityCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),EVENT=id(3),OTHER=id(4),MISSING=id(5),STUDENT=id(6);
    private static final String MANAGER="synthetic-capacity-current-manager",PEER="synthetic-capacity-current-peer",
        LEARNER="synthetic-capacity-current-learner",READER="synthetic-capacity-current-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String manager,LocalDate day){
        String route(UUID event){return "/api/v1/schools/"+school+"/calendar-events/"+event+"/registration-capacity";}
        LocalDate opens(){return day.plusDays(1);}
        LocalDate closes(){return day.plusDays(10);}
    }

    @Test void exactCreateReviseAndNoOpPreservePublishedEventAndExistingSeatHistory()throws Exception {
        var f=fixture(MANAGER,false);var peer=fixture(PEER,true);var peerBefore=stored(peer);
        var protectedBefore=protectedRows(f);
        configure(f,EVENT,READER,3,true,0).andExpect(status().isForbidden());
        configure(peer,EVENT,MANAGER,3,true,1).andExpect(status().isForbidden());
        configure(f,MISSING,MANAGER,3,true,0).andExpect(status().isNotFound());
        configure(f,EVENT,MANAGER,3,true,0).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.eventId").value(EVENT.toString()))
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.length()").value(2));
        var created=stored(f);
        configure(f,EVENT,MANAGER,3,true,1).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(stored(f)).isEqualTo(created);
        configure(f,EVENT,MANAGER,5,false,1).andExpect(status().isOk())
            .andExpect(jsonPath("$.eventId").value(EVENT.toString())).andExpect(jsonPath("$.revision").value(2));
        var revised=stored(f);
        configure(f,EVENT,MANAGER,3,true,1).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(revised);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_event_seat_config where school_id=? and event_id=? and capacity=5 and enabled=false and opens_on=? and closes_on=? and revision=2",f.school(),EVENT,f.opens(),f.closes())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and action='calendar.registration.capacity_configured'",f.school(),MANAGER,EVENT)).isEqualTo(2);
        }
        assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void currentAuthorityAfterActualEventLookupWaitPrecedesMissingOrConflict()throws Exception{
        for(UUID event:List.of(EVENT,MISSING)){
            var f=fixture(MANAGER,true);var peer=fixture(PEER,true);
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_calendar_event in access exclusive mode");
                var pending=pool.submit(()->configure(f,event,MANAGER,3,true,0).andReturn().getResponse().getStatus());
                try{await(observer,pid,"%from school_calendar_event%",pending);lose(blocker,f,"manage");blocker.commit();}
                finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void currentAuthorityAfterActualConfigWaitProtectsAnOtherwiseNoOpReceipt()throws Exception{
        var f=fixture(MANAGER,true);var peer=fixture(PEER,true);var before=stored(f);var peerBefore=stored(peer);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_event_seat_config in access exclusive mode");
            var pending=pool.submit(()->configure(f,EVENT,MANAGER,3,true,1).andReturn().getResponse().getStatus());
            try{await(observer,pid,"%from school_event_seat_config%",pending);lose(blocker,f,"member");blocker.commit();}
            finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realAuditWaitRollsBackBothCapacityWritesOnLateCurrentAuthorityLoss()throws Exception{
        for(boolean existing:List.of(false,true))for(String loss:List.of("manage","member","calendar","registration")){
            var f=fixture(MANAGER,existing);var peer=fixture(PEER,true);
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->configure(f,EVENT,MANAGER,5,false,existing?1:0).andReturn().getResponse());
                try{await(observer,pid,"%insert into audit_event%",pending);lose(blocker,f,loss);blocker.commit();}
                finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as("existing="+existing+" "+loss).isEqualTo(403);
                assertThat(json.readTree(result.getContentAsString())).isEqualTo(json.createObjectNode()
                    .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",f.route(EVENT)));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void currentSchoolDateAfterActualAuthorityTableWaitPreventsExpiredCapacityChange()throws Exception{
        var f=fixture(MANAGER,false);var peer=fixture(PEER,true);var peerBefore=stored(peer);
        String earlierZone="Pacific/Honolulu",laterZone="Pacific/Kiritimati";
        LocalDate earlier,later;
        try(var c=db()){
            // Both pairs are exactly 24 hours apart; avoid approaching the
            // first pair's midnight by selecting the one-hour earlier pair.
            if(count(c,"select case when extract(hour from clock_timestamp() at time zone 'Pacific/Honolulu')=23 then 1 else 0 end")==1){
                earlierZone="Pacific/Pago_Pago";laterZone="Pacific/Apia";
            }
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone ?)::date,(clock_timestamp() at time zone ?)::date")){
                p.setString(1,earlierZone);p.setString(2,laterZone);
                try(var rows=p.executeQuery()){rows.next();earlier=rows.getObject(1,LocalDate.class);later=rows.getObject(2,LocalDate.class);}
            }
            assertThat(later).isEqualTo(earlier.plusDays(1));
            exec(c,"update school set timezone=? where id=?",earlierZone,f.school());
            exec(c,"update school_calendar_event set starts_on=?,ends_on=? where school_id=? and id=?",later,later,f.school(),EVENT);
        }
        configureDates(f,EVENT,MANAGER,3,true,0,earlier.minusDays(1),earlier).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1));
        var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table role_permission in access exclusive mode");
            var pending=pool.submit(()->configureDates(f,EVENT,MANAGER,5,true,1,earlier.minusDays(1),earlier).andReturn().getResponse().getStatus());
            try{await(observer,pid,"%join role_permission%",pending);
                exec(blocker,"update school set timezone=? where id=?",laterZone,f.school());blocker.commit();
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(409);
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    private ResultActions configure(Fixture f,UUID event,String actor,int capacity,boolean enabled,long revision)throws Exception{
        return configureDates(f,event,actor,capacity,enabled,revision,f.opens(),f.closes());
    }
    private ResultActions configureDates(Fixture f,UUID event,String actor,int capacity,boolean enabled,long revision,LocalDate opens,LocalDate closes)throws Exception{
        return mvc.perform(put(f.route(event)).with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content(json.writeValueAsString(Map.of("capacity",capacity,"enabled",enabled,"expectedRevision",revision,
                "opensOn",opens.toString(),"closesOn",closes.toString()))));
    }
    private static void lose(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "manage"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='event_registration.capacity.manage'",f.school(),f.role());
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.manager());
            case "calendar","registration"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key=?",f.school(),loss.equals("calendar")?"calendar":"event_registration");
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String manager,boolean existing)throws Exception{
        UUID school=UUID.randomUUID();UUID role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            LocalDate day;
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var result=p.executeQuery()){
                if(!result.next())throw new AssertionError("Synthetic school clock unavailable");
                day=result.getObject(1,LocalDate.class);
            }
            var f=new Fixture(school,role,manager,day);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic event capacity','#164E63','UTC','en-IN',false)",school,"synth-event-cap-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'calendar',true,1),(?,'event_registration',true,1)",school,school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,LEARNER,school,READER);
            UUID reader=UUID.randomUUID();
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic capacity manager'),(?,?,'Synthetic capacity reader')",school,role,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,manager,role,school,READER,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'event_registration.capacity.manage'),(?,?,'event_registration.capacity.read')",school,role,school,reader);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,day.minusDays(30),day.plusDays(90));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-CAPACITY-LEARNER','Synthetic learner')",school,STUDENT);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            exec(c,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,timestamptz '2020-01-01 00:00:00+00')",school,STUDENT,LEARNER);
            for(UUID event:List.of(EVENT,OTHER)){
                exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic event','EVENT',?,?,'PUBLISHED',1)",school,event,YEAR,CLASS,day.plusDays(30),day.plusDays(31));
                if(existing||event.equals(OTHER)){
                    exec(c,"insert into school_event_seat_config(school_id,event_id,capacity,opens_on,closes_on,enabled,revision) values (?,?,3,?,?,true,1)",school,event,f.opens(),f.closes());
                    exec(c,"insert into school_event_registration_seat(school_id,event_id,id,student_id,actor_subject,linked_at,operation_id,registered_at) values (?,?,?,?,?,timestamptz '2020-01-01 00:00:00+00',?,clock_timestamp())",school,event,UUID.randomUUID(),STUDENT,LEARNER,UUID.randomUUID());
                }
            }
            c.commit();return f;
        }
    }
    private static List<String> protectedRows(Fixture f)throws Exception{return digest(f,List.of("school_calendar_event","school_event_registration_seat"));}
    private static List<String> stored(Fixture f)throws Exception{return digest(f,List.of("school_calendar_event","school_event_registration_seat","school_event_seat_config","audit_event"));}
    private static List<String> digest(Fixture f,List<String> tables)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:tables){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var result=p.executeQuery()){result.next();out.add(result.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected capacity wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var result=p.executeQuery()){result.next();return result.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a2740000-0000-4000-8000-%012d".formatted(n));}
}
