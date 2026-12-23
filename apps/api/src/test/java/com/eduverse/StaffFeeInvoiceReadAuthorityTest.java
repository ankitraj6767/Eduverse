package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(StaffFeeInvoiceReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffFeeInvoiceReadAuthorityTest {
    static final UUID YEAR=id(1),PLAN=id(2),OTHER_PLAN=id(3),STUDENT=id(4),DRAFT=id(5),ISSUED=id(6),MISSING=id(7);
    static final String READER="synthetic-invoice-read-authority",PEER="synthetic-invoice-peer-authority",
        MANAGER="synthetic-invoice-manage-only",ISSUER="synthetic-invoice-issue-only";
    static final String REF_DRAFT="FEE-"+"A".repeat(32),REF_ISSUED="FEE-"+"B".repeat(32);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic invoice identities");};}}
    record Fixture(UUID school,UUID role,String reader){
        String path(){return "/api/v1/schools/"+school+"/fee-invoices";}
    }

    @Test void exactCurrentReadRetainsOriginalDtoPagingDraftIssuedAndPeerIsolation()throws Exception{
        var f=fixture(READER,111);var peer=fixture(PEER,222);
        var before=stored(f);var peerBefore=stored(peer);
        mvc.perform(get(f.path())).andExpect(status().isUnauthorized());
        mvc.perform(get(f.path()).queryParam("limit","1").with(auth(READER)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(DRAFT.toString()))
            .andExpect(jsonPath("$[0].state").value("DRAFT"));
        mvc.perform(get(f.path()).queryParam("limit","1").queryParam("after",DRAFT.toString()).with(auth(READER)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(ISSUED.toString()))
            .andExpect(jsonPath("$[0].state").value("ISSUED"));
        mvc.perform(get(f.path()).queryParam("after",ISSUED.toString()).with(auth(READER)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(0));
        for(UUID invoice:List.of(DRAFT,ISSUED)){
            read(f.path()+"/"+invoice,READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.invoice.id").value(invoice.toString())).andExpect(jsonPath("$.invoice.studentId").value(STUDENT.toString()))
                .andExpect(jsonPath("$.invoice.currency").value("INR")).andExpect(jsonPath("$.totalMinor").value(111))
                .andExpect(jsonPath("$.lines[0].label").value("Synthetic installment"));
            read(peer.path()+"/"+invoice,PEER).andExpect(status().isOk()).andExpect(jsonPath("$.totalMinor").value(222));
            read(peer.path()+"/"+invoice,READER).andExpect(status().isForbidden());
        }
        read(f.path()+"/"+MISSING,READER).andExpect(status().isNotFound());
        for(String actor:List.of(MANAGER,ISSUER)){
            read(f.path(),actor).andExpect(status().isForbidden());
            read(f.path()+"/"+DRAFT,actor).andExpect(status().isForbidden());
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    private enum Loss {GRANT,MEMBER,SCHOOL,MISSING_AFTER_GRANT,EMPTY_AFTER_GRANT}
    @Test void actualRelationWaitReprovesCurrentAuthorityForListDetailAndAbsence()throws Exception{
        for(Loss loss:Loss.values()){
            var f=fixture(READER,111);var before=stored(f);
            String relation=(loss==Loss.MEMBER||loss==Loss.SCHOOL)?"fee_invoice_line":"fee_invoice";
            String path=switch(loss){
                case GRANT,EMPTY_AFTER_GRANT -> f.path();
                case MEMBER -> f.path()+"/"+DRAFT;
                case SCHOOL -> f.path()+"/"+ISSUED;
                case MISSING_AFTER_GRANT -> f.path()+"/"+MISSING;
            };
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var task=pool.submit(()->{
                    var req=get(path).with(auth(READER));
                    if(loss==Loss.EMPTY_AFTER_GRANT)req.queryParam("after",ISSUED.toString());
                    return mvc.perform(req).andReturn().getResponse();
                });
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query like ?",pid,"%"+relation+"%")==0){
                        if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected invoice relation wait");
                        Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                    }
                    try(var c=db()){
                        switch(loss){
                            case GRANT,MISSING_AFTER_GRANT,EMPTY_AFTER_GRANT -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='fees.read'",f.school(),f.role());
                            case MEMBER -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                            case SCHOOL -> exec(c,"update school set active=false where id=?",f.school());
                        }
                    }
                }finally{blocker.rollback();}
                var result=task.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
                String body=result.getContentAsString();
                if(!body.isBlank()){
                    var denied=json.readTree(body);
                    assertThat(denied.isObject()).isTrue();
                    if(denied.has("instance")){
                        assertThat(denied.path("instance").asText()).isEqualTo(path);
                        ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
                    }
                    assertThat(denied.toString()).doesNotContain(REF_DRAFT,REF_ISSUED,STUDENT.toString(),DRAFT.toString(),ISSUED.toString(),
                        "Synthetic installment","totalMinor","amountMinor","studentId","planId","reference");
                }
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions read(String path,String actor)throws Exception{return mvc.perform(get(path).with(auth(actor)));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String reader,long amount)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        var start=LocalDate.of(2028,1,1);
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic staff invoice','#164E63','UTC','en-IN',false)",school,"synth-invoice-read-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,start,start.plusDays(300));
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-INV','Synthetic fictional learner')",school,STUDENT);
            exec(c,"insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values (?,?,?,'Synthetic plan A','INR',true,1),(?,?,?,'Synthetic plan B','INR',true,1)",school,PLAN,YEAR,school,OTHER_PLAN,YEAR);
            grant(c,school,reader,role,"fees.read");
            grant(c,school,MANAGER,UUID.randomUUID(),"fees.manage");
            grant(c,school,ISSUER,UUID.randomUUID(),"fees.issue");
            exec(c,"insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,issued_at,revision) values (?,?,?,?,?,'INR','DRAFT',null,0),(?,?,?,?,?,'INR','ISSUED',clock_timestamp(),1)",school,DRAFT,PLAN,STUDENT,REF_DRAFT,school,ISSUED,OTHER_PLAN,STUDENT,REF_ISSUED);
            for(UUID invoice:List.of(DRAFT,ISSUED))exec(c,"insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values (?,?,1,'Synthetic installment',?,?)",school,invoice,amount,start.plusDays(10));
            c.commit();return new Fixture(school,role,reader);
        }
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,String permission)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("fee_invoice","fee_invoice_line","fee_plan","fee_plan_line","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1570000-0000-4000-8000-%012d".formatted(n));}
}
