package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(FeePlanReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class FeePlanReadCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),FIRST=id(3),CLOSED=id(4),UNKNOWN=id(5);
    private static final String READER="synthetic-fee-plan-read",MANAGER="synthetic-fee-plan-manage",
        BOTH="synthetic-fee-plan-both",ISSUER="synthetic-fee-plan-issuer",PEER="synthetic-fee-plan-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID readerRole,UUID managerRole,String reader){
        String root(){return "/api/v1/schools/"+school+"/fee-plans";}
    }

    @Test void currentReadOrManageRetainsExactClosedPlanLinesAndBoundedPaging()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        for(String actor:List.of(READER,MANAGER,BOTH)){
            list(f,actor,null,1).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(FIRST.toString()))
                .andExpect(jsonPath("$[0].published").value(true));
            list(f,actor,FIRST,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].id").value(CLOSED.toString())).andExpect(jsonPath("$[0].published").value(false));
            list(f,actor,CLOSED,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            detail(f,actor,CLOSED).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith("application/json")).andExpect(jsonPath("$.plan.id").value(CLOSED.toString()))
                .andExpect(jsonPath("$.plan.yearId").value(YEAR.toString()))
                .andExpect(jsonPath("$.plan.classId").value(CLASS.toString()))
                .andExpect(jsonPath("$.plan.label").value("Synthetic closed "+READER))
                .andExpect(jsonPath("$.plan.revision").value(2)).andExpect(jsonPath("$.plan.currency").value("INR"))
                .andExpect(jsonPath("$.plan.currencyMinorDigits").value(2)).andExpect(jsonPath("$.totalMinor").value(12595))
                .andExpect(jsonPath("$.lines.length()").value(2)).andExpect(jsonPath("$.lines[0].label").value("Synthetic first"))
                .andExpect(jsonPath("$.lines[0].dueOn").value("2032-02-29")).andExpect(jsonPath("$.lines[0].amountMinor").value(12345))
                .andExpect(jsonPath("$.lines[1].label").value("Synthetic second")).andExpect(jsonPath("$.lines[1].amountMinor").value(250));
            currencies(f,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$[?(@.code == 'INR')].currencyMinorDigits").value(org.hamcrest.Matchers.contains(2)));
            detail(f,actor,UNKNOWN).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith("application/problem+json")).andExpect(jsonPath("$.status").value(404));
        }
        for(String actor:List.of(ISSUER,PEER)){
            list(f,actor,null,10).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"));
            detail(f,actor,CLOSED).andExpect(status().isForbidden());
            detail(f,actor,UNKNOWN).andExpect(status().isForbidden());
            currencies(f,actor).andExpect(status().isForbidden());
        }
        detail(peer,PEER,CLOSED).andExpect(status().isOk()).andExpect(jsonPath("$.plan.label").value("Synthetic closed "+PEER));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualHeaderAndLineRelationWaitsReprovePermissionMembershipSchoolModuleBeforeResponse()throws Exception{
        var gates=new ArrayList<>(List.of("list","header","missing","lines","school","fallback"));
        // Fees is core unless the existing catalog contains its optional module.
        // Do not create a new catalog entry or grant for this rehearsal.
        try(var c=db()){
            if(count(c,"select count(*) from school_module_catalog where module_key='fees'")==1)gates.add("module");
        }
        for(String gate:gates){
            var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String relation=gate.equals("lines")?"fee_plan_line":"fee_plan";
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var pending=pool.submit(()->switch(gate){
                    case "list"->list(f,READER,FIRST,1).andReturn().getResponse();
                    case "missing"->detail(f,READER,UNKNOWN).andReturn().getResponse();
                    case "fallback"->detail(f,BOTH,CLOSED).andReturn().getResponse();
                    case "lines"->detail(f,MANAGER,CLOSED).andReturn().getResponse();
                    default->detail(f,READER,CLOSED).andReturn().getResponse();
                });
                try {
                    await(observer,pid,"%from "+relation+"%",pending);
                    try(var other=db()){
                        switch(gate){
                            case "header"->exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                            case "school"->exec(other,"update school set active=false where id=?",f.school());
                            case "module"->exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='fees'",f.school());
                            case "lines"->exec(other,"delete from role_permission where school_id=? and role_id=? and permission='fees.manage'",f.school(),f.managerRole());
                            default->exec(other,"delete from role_permission where school_id=? and role_id=? and permission='fees.read'",f.school(),f.readerRole());
                        }
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                if(gate.equals("fallback")){
                    assertThat(response.getStatus()).isEqualTo(200);
                    assertThat(response.getContentAsString()).contains("Synthetic closed "+READER);
                }else{
                    assertThat(response.getStatus()).as(gate).isEqualTo(403);
                    assertThat(org.springframework.http.MediaType.parseMediaType(response.getContentType()).isCompatibleWith(org.springframework.http.MediaType.APPLICATION_PROBLEM_JSON)).isTrue();
                    assertThat(response.getContentAsString()).doesNotContain("Synthetic closed","Synthetic first","amountMinor");
                }
                assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions list(Fixture f,String actor,UUID after,int limit)throws Exception{
        var r=get(f.root()).queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)r.queryParam("after",after.toString());
        return mvc.perform(r);
    }
    private ResultActions detail(Fixture f,String actor,UUID id)throws Exception{
        return mvc.perform(get(f.root()+"/"+id).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions currencies(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()+"/currencies").with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String reader)throws Exception {
        UUID school=UUID.randomUUID(),readRole=UUID.randomUUID(),manageRole=UUID.randomUUID(),issueRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic fee read','#164E63','UTC','en-IN',false)",school,"synth-fee-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) select ?,module_key,true,1 from school_module_catalog where module_key='fees'",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?),(?,?)",school,reader,school,MANAGER,school,BOTH,school,ISSUER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reader'),(?,?,'Synthetic manager'),(?,?,'Synthetic issuer')",school,readRole,school,manageRole,school,issueRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?),(?,?,?),(?,?,?)",school,reader,readRole,school,MANAGER,manageRole,school,BOTH,readRole,school,BOTH,manageRole,school,ISSUER,issueRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'fees.read'),(?,?,'fees.manage'),(?,?,'fees.issue')",school,readRole,school,manageRole,school,issueRole);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values (?,?,?,?,'Synthetic published','INR',true,1),(?,?,?,?,?,'INR',false,2)",school,FIRST,YEAR,CLASS,school,CLOSED,YEAR,CLASS,"Synthetic closed "+reader);
            exec(c,"insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic first',12345,date '2032-02-29'),(?,?,2,'Synthetic second',250,date '2032-06-01')",school,CLOSED,school,CLOSED);
            c.commit();
        }
        return new Fixture(school,readRole,manageRole,reader);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:List.of("fee_plan","fee_plan_line","fee_invoice","fee_invoice_line","fee_recorded_payment","fee_recorded_payment_reversal","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected fee plan read wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a18f0000-0000-4000-8000-%012d".formatted(n));}
}
