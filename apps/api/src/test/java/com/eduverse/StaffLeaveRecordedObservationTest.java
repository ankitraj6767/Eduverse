package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StaffLeaveRecordedObservationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffLeaveRecordedObservationTest {
    private static final UUID CATEGORY=id(1),OLD=id(2),OLD_OPERATION=id(3);
    private static final String STAFF="synthetic-leave-observation-staff",OTHER="synthetic-leave-observation-other",
        REVIEWER="synthetic-leave-observation-reviewer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}}
    record Fixture(UUID school,UUID role,UUID operation,LocalDate from,LocalDate to){
        String root(){return "/api/v1/schools/"+school+"/my-staff-leave/requests";}
        String point(){return root()+"/recorded-observation";}
        String body(){return body(operation,CATEGORY,from,to);}
        static String body(UUID operation,UUID category,LocalDate from,LocalDate to){
            return "{\"operationId\":\""+operation+"\",\"categoryId\":\""+category+"\",\"startsOn\":\""+from+"\",\"endsOn\":\""+to+"\"}";
        }
    }

    @Test void exactRecordedOwnCurrentReceiptAndHistoricalReplayNeverWrite()throws Exception{
        var f=fixture();var peer=fixture();
        var beforePeer=snapshot(peer);
        var initial=submit(f).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.revision").value(0))
            .andReturn().getResponse();
        var id=UUID.fromString(json.readTree(initial.getContentAsByteArray()).get("id").asText());
        var before=snapshot(f);
        var observed=observe(f,STAFF,f.body()).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse();
        assertThat(json.readTree(observed.getContentAsByteArray())).isEqualTo(json.readTree(initial.getContentAsByteArray()));
        assertThat(json.readTree(observed.getContentAsByteArray()).size()).isEqualTo(7);
        for(String malformed:List.of(
            Fixture.body(UUID.randomUUID(),CATEGORY,f.from(),f.to()),
            Fixture.body(f.operation(),UUID.randomUUID(),f.from(),f.to()),
            Fixture.body(f.operation(),CATEGORY,f.from().plusDays(1),f.to()),
            Fixture.body(f.operation(),CATEGORY,f.from(),f.to().plusDays(1)))){
            observe(f,STAFF,malformed).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().string(""));
        }
        observe(f,OTHER,f.body()).andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(peer,STAFF,f.body()).andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(f,REVIEWER,f.body()).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
        mvc.perform(put("/api/v1/schools/"+f.school()+"/staff-leave/review/"+id+"/decision")
            .with(jwt().jwt(j->j.subject(REVIEWER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"decision\":\"APPROVE\",\"expectedRevision\":0}")).andExpect(status().isOk());
        try(var c=db()){
            exec(c,"update school_leave_category set enabled=false,label='Changed category',revision=revision+1 where school_id=? and id=?",f.school(),CATEGORY);
            exec(c,"insert into school_staff_leave(school_id,id,staff_subject,staff_label,operation_id,category_id,category_label,starts_on,ends_on,title) values (?,?,?,'Synthetic staff',?,?,'Original historical',date '2020-01-02',date '2020-01-03','Synthetic historical')",
                f.school(),OLD,STAFF,OLD_OPERATION,CATEGORY);
        }
        var after=snapshot(f);
        observe(f,STAFF,f.body()).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("APPROVED"))
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.categoryLabel").value("General leave"));
        String historic=Fixture.body(OLD_OPERATION,CATEGORY,LocalDate.of(2020,1,2),LocalDate.of(2020,1,3));
        observe(f,STAFF,historic).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(OLD.toString()))
            .andExpect(jsonPath("$.categoryLabel").value("Original historical"));
        // Old idempotent POST remains compatible, including prior approved
        // state and category-disabled historical original; observation never sends it.
        submit(f).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(id.toString()))
            .andExpect(jsonPath("$.state").value("APPROVED")).andExpect(jsonPath("$.revision").value(1));
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(beforePeer);
    }

    @Test void strictObservationWireNeverInterpretsOtherFieldsOrDuplicateKeys()throws Exception{
        var f=fixture();var before=snapshot(f);
        String body=f.body();
        for(String invalid:List.of(
            body.replace("\"operationId\":","\"unknown\":"),
            body.replace("\"operationId\":","\"operationId\":\""+f.operation()+"\",\"operationId\":"),
            body.replace(f.from().toString(),"2026-02-30"),
            body.replace(f.operation().toString(),f.operation().toString().toUpperCase(java.util.Locale.ROOT)),
            body.substring(0,body.length()-1)+",\"staffSubject\":\"synthetic\"}",
            body+" {}", "[]", "{}")){
            observe(f,STAFF,invalid).andExpect(status().isBadRequest());
        }
        mvc.perform(post(f.point()).queryParam("retry","true").with(jwt().jwt(j->j.subject(STAFF)))
            .contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isBadRequest());
        mvc.perform(post(f.point()).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isUnauthorized());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void realObservationBehindExistingWriterSeesOnlyCommittedExactReceipt()throws Exception{
        var f=fixture();var peer=fixture();var beforePeer=snapshot(peer);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->submit(f).andReturn().getResponse());
            try{
                await(blocker,"insert into audit_event");
                long blockerPid=count(blocker,"select pg_backend_pid()");
                long writerPid=count(blocker,"select pid from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike '%insert into audit_event%'",blockerPid);
                var observer=pool.submit(()->observe(f,STAFF,f.body()).andReturn().getResponse());
                await(blocker,writerPid,"pg_advisory_xact_lock_shared");
                blocker.rollback();
                var saved=writer.get(30,TimeUnit.SECONDS);var observed=observer.get(30,TimeUnit.SECONDS);
                assertThat(saved.getStatus()).isEqualTo(201);assertThat(observed.getStatus()).isEqualTo(200);
                assertThat(observed.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(json.readTree(observed.getContentAsByteArray())).isEqualTo(json.readTree(saved.getContentAsByteArray()));
            }finally{blocker.rollback();}
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_staff_leave where school_id=? and operation_id=?",f.school(),f.operation())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='leave.request.created'",f.school())).isOne();
        }
        assertThat(snapshot(peer)).isEqualTo(beforePeer);
    }

    @Test void realObservationWaitRechecksOwnGrantAfterExactWriterAndTableWaits()throws Exception{
        for(String mode:List.of("person","table")){
            var f=fixture();var peer=fixture();
            submit(f).andExpect(status().isCreated());
            var before=snapshot(f);var beforePeer=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                if(mode.equals("person"))exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:leave:"+f.school()+":"+STAFF);
                else exec(blocker,"lock table school_staff_leave in access exclusive mode");
                var pending=pool.submit(()->observe(f,STAFF,f.body()).andReturn().getResponse());
                try{
                    await(blocker,mode.equals("person")?"pg_advisory_xact_lock_shared":"from school_staff_leave");
                    exec(blocker,"delete from role_permission where school_id=? and role_id=? and permission='leave.request'",f.school(),f.role());
                    blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                assertThat(response.getContentAsString()).doesNotContain("General leave","operationId","categoryId","startsOn");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
        }
    }

    @Test void realRequestAuditWaitThenCurrentGrantMembershipOrModuleLossRollsBackCreation()throws Exception{
        for(String mode:List.of("grant","membership","module")){
            var f=fixture();var peer=fixture();var before=snapshot(f);var beforePeer=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->submit(f).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    try(var other=db()){
                        switch(mode){
                            case "grant"->exec(other,"delete from role_permission where school_id=? and role_id=? and permission='leave.request'",f.school(),f.role());
                            case "membership"->exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),STAFF);
                            case "module"->exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='leave'",f.school());
                            default->throw new AssertionError();
                        }
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("General leave","categoryId","startsOn");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
            observe(f,STAFF,f.body()).andExpect(status().isForbidden());
        }
    }

    private ResultActions submit(Fixture f)throws Exception{
        return mvc.perform(post(f.root()).with(jwt().jwt(j->j.subject(STAFF))).contentType(MediaType.APPLICATION_JSON).content(f.body()));
    }
    private ResultActions observe(Fixture f,String actor,String body)throws Exception{
        return mvc.perform(post(f.point()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),otherRole=UUID.randomUUID(),reviewRole=UUID.randomUUID(),operation=UUID.randomUUID();
        LocalDate from=LocalDate.now(ZoneOffset.UTC).plusDays(2);
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic leave observation','#164E63','UTC','en-IN',false)",school,"synth-leave-observation-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'leave',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,STAFF,school,OTHER,school,REVIEWER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic staff'),(?,?,'Synthetic other'),(?,?,'Synthetic reviewer')",school,role,school,otherRole,school,reviewRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,STAFF,role,school,OTHER,otherRole,school,REVIEWER,reviewRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'leave.request'),(?,?,'leave.request'),(?,?,'leave.review')",school,role,school,otherRole,school,reviewRole);
            exec(c,"insert into school_leave_category(school_id,id,code,label) values (?,?,'GENERAL','General leave')",school,CATEGORY);
            c.commit();
        }
        return new Fixture(school,role,operation,from,from.plusDays(1));
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_staff_leave","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        await(blocker,count(blocker,"select pg_backend_pid()"),marker);
    }
    private static void await(Connection blocker,long pid,String marker)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected leave observation wait");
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
    private static UUID id(int n){return UUID.fromString("a171f000-0000-4000-8000-%012d".formatted(n));}
}
