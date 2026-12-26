package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(FacilityMaintenanceRecordedObservationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class FacilityMaintenanceRecordedObservationTest {
    private static final UUID CATEGORY=id(1),FACILITY=id(2);
    private static final String REPORTER="synthetic-maintenance-observation-reporter",OTHER="synthetic-maintenance-observation-other",
        MANAGER="synthetic-maintenance-observation-manager";
    private static final String SUMMARY="Synthetic light flickers";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic only");};}}
    record Fixture(UUID school,UUID role,UUID operation){
        String root(){return "/api/v1/schools/"+school+"/facilities/categories/"+CATEGORY+"/items/"+FACILITY+"/maintenance";}
        String own(){return root()+"/my-requests";}
        String point(){return own()+"/recorded-observation";}
        String body(){return payload("LIGHTING"," "+SUMMARY+" ",operation);}
    }

    @Test void exactOwnObservationOfCurrentRecordedStateNeverChangesHistoricalReplay()throws Exception{
        var f=fixture();var peer=fixture();var beforePeer=snapshot(peer);
        var created=submit(f).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(0)).andReturn().getResponse();
        var original=json.readTree(created.getContentAsByteArray());UUID request=UUID.fromString(original.get("id").asText());
        var before=snapshot(f);
        var observed=observe(f,REPORTER,payload("LIGHTING",SUMMARY,f.operation())).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        assertThat(json.readTree(observed.getContentAsByteArray())).isEqualTo(original);
        assertThat(original.size()).isEqualTo(3);
        assertThat(original.toString()).doesNotContain(SUMMARY,"summary","operationId","reporter");
        for(String mismatched:List.of(payload("LIGHTING",SUMMARY,UUID.randomUUID()),
            payload("HVAC",SUMMARY,f.operation()),payload("LIGHTING","Different synthetic issue",f.operation())))
            observe(f,REPORTER,mismatched).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().string(""));
        observe(f,OTHER,f.body()).andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(peer,REPORTER,f.body()).andExpect(status().isNotFound()).andExpect(content().string(""));
        observe(f,MANAGER,f.body()).andExpect(status().isForbidden());
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
        mvc.perform(put(f.root()+"/requests/"+request+"/state").with(jwt().jwt(j->j.subject(MANAGER)))
            .contentType(MediaType.APPLICATION_JSON).content("{\"state\":\"TRIAGED\",\"expectedRevision\":0}"))
            .andExpect(status().isOk());
        try(var c=db()){
            exec(c,"update school_facility set state='RETIRED',revision=revision+1 where school_id=? and category_id=? and id=?",f.school(),CATEGORY,FACILITY);
        }
        var after=snapshot(f);
        observe(f,REPORTER,f.body()).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(request.toString()))
            .andExpect(jsonPath("$.state").value("TRIAGED")).andExpect(jsonPath("$.revision").value(1));
        // Existing POST replay retains original OPEN0 even after progression/retirement.
        submit(f).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(request.toString()))
            .andExpect(jsonPath("$.state").value("OPEN")).andExpect(jsonPath("$.revision").value(0));
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(beforePeer);
    }

    @Test void exactClosedObservationInputRejectsUnknownAndAmbiguousPayloads()throws Exception{
        var f=fixture();var before=snapshot(f);
        String body=f.body();
        for(String invalid:List.of(payload("PERSON",SUMMARY,f.operation()),
            payload("LIGHTING","a".repeat(121),f.operation()),payload("LIGHTING","Two\\nlines",f.operation()),
            body.replace("\"kind\":","\"kind\":\"LIGHTING\",\"kind\":"),
            body.substring(0,body.length()-1)+",\"reporterId\":\"synthetic\"}",
            body+" {}","[]","{}")){
            observe(f,REPORTER,invalid).andExpect(status().isBadRequest());
        }
        mvc.perform(post(f.point()).queryParam("retry","true").with(jwt().jwt(j->j.subject(REPORTER)))
            .contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isBadRequest());
        mvc.perform(post(f.point()).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isUnauthorized());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void uncommittedNativeReportIsNotInventedByReadOnlyObservation()throws Exception{
        var f=fixture();var peer=fixture();var beforePeer=snapshot(peer);
        try(var blocker=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->submit(f).andReturn().getResponse());
            try{
                await(blocker,"insert into audit_event");
                // Uncommitted row is invisible; empty observation authorizes no retry.
                var observer=pool.submit(()->observe(f,REPORTER,f.body()).andReturn().getResponse());
                var absent=observer.get(15,TimeUnit.SECONDS);
                assertThat(absent.getStatus()).isEqualTo(404);
                assertThat(absent.getContentAsString()).isEmpty();
                blocker.rollback();
                var saved=writer.get(30,TimeUnit.SECONDS);
                assertThat(saved.getStatus()).isEqualTo(201);
                var observed=observe(f,REPORTER,f.body()).andExpect(status().isOk()).andReturn().getResponse();
                assertThat(json.readTree(observed.getContentAsByteArray())).isEqualTo(json.readTree(saved.getContentAsByteArray()));
            }finally{blocker.rollback();}
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_facility_maintenance where school_id=? and operation_id=?",f.school(),f.operation())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='facility.maintenance.reported'",f.school())).isOne();
        }
        assertThat(snapshot(peer)).isEqualTo(beforePeer);
    }

    @Test void actualObservationQueryWaitRechecksCurrentReporterAuthority()throws Exception{
        for(String loss:List.of("grant","membership","module")){
            var f=fixture();var peer=fixture();submit(f).andExpect(status().isCreated());
            var before=snapshot(f);var beforePeer=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table school_facility_maintenance in access exclusive mode");
                var pending=pool.submit(()->observe(f,REPORTER,f.body()).andReturn().getResponse());
                try{
                    await(blocker,"from school_facility_maintenance");
                    revoke(blocker,f,loss);blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                assertThat(response.getContentAsString()).doesNotContain(SUMMARY,"operationId","revision","state");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
        }
    }

    @Test void actualNativeAuditWaitThenCurrentReporterLossRollsBackNewReport()throws Exception{
        for(String loss:List.of("grant","membership","module")){
            var f=fixture();var peer=fixture();var before=snapshot(f);var beforePeer=snapshot(peer);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->submit(f).andReturn().getResponse());
                try{
                    await(blocker,"insert into audit_event");
                    try(var c=db()){revoke(c,f,loss);}
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain(SUMMARY,"operationId","revision","state");
            }
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(beforePeer);
            observe(f,REPORTER,f.body()).andExpect(status().isForbidden());
        }
    }

    private static void revoke(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "grant"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='facilities.maintenance.report'",f.school(),f.role());
            case "membership"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),REPORTER);
            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='facilities'",f.school());
            default->throw new AssertionError();
        }
    }
    private ResultActions submit(Fixture f)throws Exception{
        return mvc.perform(post(f.own()).with(jwt().jwt(j->j.subject(REPORTER))).contentType(MediaType.APPLICATION_JSON).content(f.body()));
    }
    private ResultActions observe(Fixture f,String actor,String body)throws Exception{
        return mvc.perform(post(f.point()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String payload(String kind,String summary,UUID operation){
        return "{\"kind\":\""+kind+"\",\"summary\":\""+summary+"\",\"operationId\":\""+operation+"\"}";
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),otherRole=UUID.randomUUID(),manageRole=UUID.randomUUID(),operation=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic maintenance','#164E63','UTC','en-IN',false)",school,"synth-maint-observation-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'facilities',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,REPORTER,school,OTHER,school,MANAGER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reporter'),(?,?,'Synthetic other'),(?,?,'Synthetic manager')",school,role,school,otherRole,school,manageRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,REPORTER,role,school,OTHER,otherRole,school,MANAGER,manageRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'facilities.maintenance.report'),(?,?,'facilities.maintenance.report'),(?,?,'facilities.maintenance.manage')",school,role,school,otherRole,school,manageRole);
            exec(c,"insert into school_facility_category(school_id,id,code,label) values (?,?,'LAB','Synthetic category')",school,CATEGORY);
            exec(c,"insert into school_facility(school_id,category_id,id,code,label,capacity,state) values (?,?,?,'LAB-1','Synthetic facility',20,'AVAILABLE')",school,CATEGORY,FACILITY);
            c.commit();
        }
        return new Fixture(school,role,operation);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_facility_maintenance","school_facility","school_facility_reservation","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected facility maintenance wait");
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
    private static UUID id(int n){return UUID.fromString("a168f000-0000-4000-8000-%012d".formatted(n));}
}
