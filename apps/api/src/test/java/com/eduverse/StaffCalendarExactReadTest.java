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
@Import(StaffCalendarExactReadTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffCalendarExactReadTest {
    static final UUID YEAR=id(1),CLASS=id(2),DRAFT=id(3),PUBLISHED=id(4),CANCELLED=id(5),UNKNOWN=id(6);
    static final String MANAGER="synthetic-calendar-exact-manager",READER="synthetic-calendar-exact-reader",
        DUAL="synthetic-calendar-exact-dual",MEMBER="synthetic-calendar-exact-member",PEER="synthetic-calendar-exact-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic calendar exact identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID readerRole,UUID dualRole,String manager){
        String list(){return "/api/v1/schools/"+school+"/calendar-events";}
        String path(UUID event){return list()+"/"+event;}
    }

    @Test void samePrivateStaffProjectionForExactKnownHistoricalOrDraftEventWithoutDateOrPage()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        mvc.perform(get(f.list()).queryParam("from","2032-01-01").queryParam("to","2032-01-01").queryParam("limit","1")
            .with(auth(READER))).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(PUBLISHED.toString()));
        for(String actor:List.of(MANAGER,READER,DUAL)){
            var draft=read(f,DRAFT,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.id").value(DRAFT.toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
                .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.state").value("DRAFT"))
                .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.startsOn").value("2032-11-01"))
                .andExpect(jsonPath("$.title").value("Synthetic private draft")).andReturn().getResponse();
            var keys=new java.util.HashSet<String>();json.readTree(draft.getContentAsString()).fieldNames().forEachRemaining(keys::add);
            assertThat(keys).containsExactlyInAnyOrder("id","yearId","classId","title","kind","startsOn","endsOn","state","revision","yearLabel","classLabel","section");
            read(f,PUBLISHED,actor).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("PUBLISHED"))
                .andExpect(jsonPath("$.kind").value("CLOSURE"));
            read(f,CANCELLED,actor).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("CANCELLED"))
                .andExpect(jsonPath("$.revision").value(2));
        }
        read(f,UNKNOWN,MANAGER).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        read(f,DRAFT,MEMBER).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        read(peer,DRAFT,MANAGER).andExpect(status().isForbidden()).andExpect(content().string(""));
        read(peer,DRAFT,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(DRAFT.toString()));
        mvc.perform(get(f.path(DRAFT))).andExpect(status().isUnauthorized());
        mvc.perform(get(f.path(DRAFT)+"?from=2032-01-01").with(auth(MANAGER))).andExpect(status().isBadRequest())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        mvc.perform(get(f.path(DRAFT)).param("after",DRAFT.toString()).with(auth(MANAGER))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(DRAFT)).contentType("application/json").content("{}").with(auth(MANAGER))).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualEventAndLabelWaitCurrentGrantMemberModuleLossDenyEvenAbsentWithoutPrivateContent()throws Exception{
        for(String loss:List.of("manage","read","member","module","absent","disabled")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String actor=loss.equals("read")?READER:MANAGER;UUID event=loss.equals("absent")?UNKNOWN:DRAFT;
            String relation=loss.equals("read")?"academic_year":"school_calendar_event";
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var pending=pool.submit(()->read(f,event,actor).andReturn().getResponse());
                try{
                    await(observer,pid,"%from school_calendar_event%",pending);
                    try(var c=db()){
                        switch(loss){
                            case "manage","absent" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.manage'",f.school(),f.managerRole());
                            case "read" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.read'",f.school(),f.readerRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                            case "module" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='calendar'",f.school());
                            case "disabled" -> exec(c,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void survivingExistingReadGrantAfterEventWaitStillReadsExactStaffRecord()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_calendar_event in access exclusive mode");
            var pending=pool.submit(()->read(f,DRAFT,DUAL).andReturn().getResponse());
            try{
                await(observer,pid,"%from school_calendar_event%",pending);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='calendar.manage'",f.school(),f.dualRole());}
            }finally{blocker.rollback();}
            var reply=pending.get(30,TimeUnit.SECONDS);
            assertThat(reply.getStatus()).isEqualTo(200);
            assertThat(json.readTree(reply.getContentAsString()).path("id").asText()).isEqualTo(DRAFT.toString());
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    private ResultActions read(Fixture f,UUID event,String actor)throws Exception{return mvc.perform(get(f.path(event)).with(auth(actor)));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected exact calendar wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic calendar exact','#164E63','UTC','en-IN',false)",school,"synth-calendar-exact-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'calendar',true,1)",school);
            UUID mr=grant(c,school,manager,"calendar.manage");UUID rr=grant(c,school,READER,"calendar.read");
            UUID dr=grant(c,school,DUAL,"calendar.manage","calendar.read");grant(c,school,MEMBER,"academics.read");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic private draft','EVENT',date '2032-11-01',date '2032-11-02','DRAFT',0)",school,DRAFT,YEAR,CLASS);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,'Synthetic published closure','CLOSURE',date '2032-01-01',date '2032-01-01','PUBLISHED',1)",school,PUBLISHED,YEAR);
            exec(c,"insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values (?,?,?,?,'Synthetic cancelled event','EVENT',date '2032-07-01',date '2032-07-01','CANCELLED',2)",school,CANCELLED,YEAR,CLASS);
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
    private static UUID id(int n){return UUID.fromString("a1710000-0000-4000-8000-%012d".formatted(n));}
}
