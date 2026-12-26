package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.OffsetDateTime;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffCertificateHistoryCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffCertificateHistoryCurrentAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),STUDENT=id(3),SIBLING=id(4),ABSENT=id(5),
        DRAFT=id(11),APPROVED=id(12),RELEASED=id(13),WITHDRAWN=id(14);
    private static final String MANAGER="synthetic-certificate-history-manager",PEER="synthetic-certificate-history-peer",
        REVIEWER="synthetic-certificate-history-reviewer",PUBLISHER="synthetic-certificate-history-publisher",
        OUTSIDER="synthetic-certificate-history-outsider",AUTHOR="synthetic-certificate-history-author";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String manager){
        String route(UUID student){return "/api/v1/schools/"+school+"/students/"+student+"/certificates";}
        String item(UUID student,UUID certificate){return route(student)+"/"+certificate;}
    }

    @Test void existingAlternativeStaffGrantsKeepExactHistoricalStatesAndBoundedCursor()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        for(String actor:List.of(MANAGER,REVIEWER,PUBLISHER)){
            read(get(f.route(STUDENT)).queryParam("limit","2"),actor).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$[0].id").value(DRAFT.toString())).andExpect(jsonPath("$[0].state").value("DRAFT"))
                .andExpect(jsonPath("$[1].id").value(APPROVED.toString())).andExpect(jsonPath("$[1].state").value("APPROVED"));
            read(get(f.route(STUDENT)).queryParam("limit","2").queryParam("after",APPROVED.toString()),actor)
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].id").value(RELEASED.toString()))
                .andExpect(jsonPath("$[0].state").value("RELEASED")).andExpect(jsonPath("$[1].id").value(WITHDRAWN.toString()))
                .andExpect(jsonPath("$[1].state").value("WITHDRAWN"));
            read(get(f.item(STUDENT,RELEASED)),actor).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(12))
                .andExpect(jsonPath("$.id").value(RELEASED.toString())).andExpect(jsonPath("$.reference").value("SYNTH-3"))
                .andExpect(jsonPath("$.kind").value("BONAFIDE")).andExpect(jsonPath("$.schoolLabel").value("Synthetic held school label"))
                .andExpect(jsonPath("$.studentLabel").value("Synthetic held learner label"))
                .andExpect(jsonPath("$.academicYearLabel").value("Synthetic held year label"))
                .andExpect(jsonPath("$.classLabel").value("Synthetic held class label"))
                .andExpect(jsonPath("$.section").value("A")).andExpect(jsonPath("$.capturedOn").value("2020-05-01"))
                .andExpect(jsonPath("$.issuedOn").value("2020-05-02")).andExpect(jsonPath("$.state").value("RELEASED"))
                .andExpect(jsonPath("$.revision").value(2));
            read(get(f.item(STUDENT,WITHDRAWN)),actor).andExpect(status().isOk())
                .andExpect(jsonPath("$.state").value("WITHDRAWN")).andExpect(jsonPath("$.revision").value(3));
        }
        read(get(f.route(STUDENT)).queryParam("limit","100"),MANAGER).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(4));
        read(get(f.route(STUDENT)).queryParam("limit","101"),MANAGER).andExpect(status().isBadRequest());
        read(get(f.route(STUDENT)).queryParam("after","not-a-uuid"),MANAGER).andExpect(status().isBadRequest());
        read(get(f.route(ABSENT)),MANAGER).andExpect(status().isNotFound());
        read(get(f.route(SIBLING)),MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        read(get(f.item(SIBLING,RELEASED)),MANAGER).andExpect(status().isNotFound());
        read(get(f.item(STUDENT,ABSENT)),MANAGER).andExpect(status().isNotFound());
        read(get(f.route(STUDENT)),OUTSIDER).andExpect(status().isForbidden());
        read(get(peer.item(STUDENT,RELEASED)),MANAGER).andExpect(status().isForbidden());
        read(get(peer.route(STUDENT)),MANAGER).andExpect(status().isForbidden());
        // Deliberately no current or historical placement row is needed for
        // these authorized historical receipts. The source year is expired.
        try(var c=db()){assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();}
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactCertificateRowWaitReprovesStaffAuthorityForBothListAndDetail()throws Exception{
        for(boolean detail:List.of(false,true))for(String loss:List.of("grant","member","module")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String path=detail?f.item(STUDENT,DRAFT):f.route(STUDENT);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"select id from school_certificate where school_id=? and student_id=? and id=? for update",f.school(),STUDENT,DRAFT);
                var pending=pool.submit(()->read(get(path),MANAGER).andReturn().getResponse());
                try{await(observer,pid,"%from school_certificate%",pending);lose(blocker,f,loss);blocker.commit();}
                finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as("detail="+detail+" "+loss).isEqualTo(403);
                assertThat(json.readTree(result.getContentAsString())).isEqualTo(json.createObjectNode()
                    .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",path));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void missingStudentAndMissingCertificateWaitsDoNotDiscloseStaleAuthority()throws Exception{
        for(boolean detail:List.of(false,true)){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String path=detail?f.item(STUDENT,ABSENT):f.route(ABSENT);
            String table=detail?"school_certificate":"student";
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+table+" in access exclusive mode");
                var pending=pool.submit(()->read(get(path),MANAGER).andReturn().getResponse());
                try{await(observer,pid,"%from "+table+"%",pending);lose(blocker,f,"grant");blocker.commit();}
                finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);
                assertThat(json.readTree(result.getContentAsString())).isEqualTo(json.createObjectNode()
                    .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",path));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions read(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static void lose(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "grant"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='certificates.draft'",f.school(),f.role());
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.manager());
            case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='certificates'",f.school());
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic live school label','#164E63','UTC','en-IN',false)",school,"synth-cert-history-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'certificates',true,1)",school);
            UUID role=grant(c,school,manager,"certificates.draft");
            grant(c,school,REVIEWER,"certificates.review");grant(c,school,PUBLISHER,"certificates.publish");
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,OUTSIDER);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'HISTORY-1','Synthetic live learner label'),(?,?,'HISTORY-2','Synthetic sibling')",school,STUDENT,school,SIBLING);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic expired year',date '2020-01-01',date '2020-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic expired class','A')",school,YEAR,CLASS);
            var ids=List.of(DRAFT,APPROVED,RELEASED,WITHDRAWN);
            var states=List.of("DRAFT","APPROVED","RELEASED","WITHDRAWN");
            for(int i=0;i<ids.size();i++){
                exec(c,"""
                    insert into school_certificate(school_id,student_id,academic_year_id,class_id,id,reference,kind,
                      school_label,student_label,academic_year_label,class_label,section,captured_on,state,revision,creator_subject,
                      approved_by,released_by,issued_on,released_at,withdrawn_at)
                    values (?,?,?,?,?,?,'BONAFIDE','Synthetic held school label','Synthetic held learner label','Synthetic held year label',
                      'Synthetic held class label','A',date '2020-05-01',?,?,?,?,?,?,?,?)
                    """,school,STUDENT,YEAR,CLASS,ids.get(i),"SYNTH-"+(i+1),states.get(i),i,AUTHOR,
                    i>=1?REVIEWER:null,i>=2?PUBLISHER:null,i>=2?LocalDate.parse("2020-05-02"):null,
                    i>=2?OffsetDateTime.parse("2020-05-02T00:00:00Z"):null,i==3?OffsetDateTime.parse("2020-05-03T00:00:00Z"):null);
            }
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:List.of("school_certificate","student","student_placement","academic_class","academic_year","audit_event")){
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected certificate history wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a2750000-0000-4000-8000-%012d".formatted(n));}
}
