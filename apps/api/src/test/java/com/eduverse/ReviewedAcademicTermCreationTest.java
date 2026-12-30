package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Map;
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
@Import(ReviewedAcademicTermCreationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedAcademicTermCreationTest {
    static final UUID YEAR=id(1),KNOWN=id(2),UNKNOWN=id(3);
    static final String MANAGER="synthetic-term-review-manager",READER="synthetic-term-review-reader",PEER="synthetic-term-review-peer",MANAGE_ONLY="synthetic-term-review-manager-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic term review identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(){return path(YEAR);}
        String path(UUID year){return "/api/v1/schools/"+school+"/academic-years/"+year+"/terms";}
    }

    static final String START="2032-03-01",END="2032-03-01",LABEL="Synthetic new term";

    @Test void canonicalReviewObservationAndLegacyCreatePreserveEqualAndOverlappingWindows()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);
        create(peer,PEER,LABEL,START,END).andExpect(status().isCreated());var peerBefore=stored(peer);
        var review=review(f,MANAGER,"  "+LABEL+"  ",START,END).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
             .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString())).andExpect(jsonPath("$.label").value(LABEL))
            .andExpect(jsonPath("$.startsOn").value(START)).andExpect(jsonPath("$.endsOn").value(END))
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW")).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(review.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","yearId","label","startsOn","endsOn","observation");
        observe(f,MANAGER,LABEL,START,END).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        var created=create(f,MANAGE_ONLY,"  "+LABEL+"  ",START,END).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        UUID id=UUID.fromString(json.readTree(created.getContentAsString()).path("id").asText());assertThat(id.version()).isEqualTo(4);
        var after=stored(f);
        observe(f,MANAGER,LABEL,START,END).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(id.toString())).andExpect(jsonPath("$.label").value(LABEL))
            .andExpect(jsonPath("$.startsOn").value(START)).andExpect(jsonPath("$.endsOn").value(END));
        review(f,MANAGER,LABEL,START,END).andExpect(status().isConflict()).andExpect(content().string(""));
        observe(f,MANAGER,LABEL,START,"2032-04-01").andExpect(status().isConflict()).andExpect(content().string(""));
        create(f,MANAGER,LABEL,"2032-01-01","2032-12-31").andExpect(status().isConflict());
        review(f,MANAGER,LABEL.toLowerCase(java.util.Locale.ROOT),START,END).andExpect(status().isOk());
        observe(peer,MANAGER,LABEL,START,END).andExpect(status().isForbidden()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(after);assertThat(stored(peer)).isEqualTo(peerBefore);
        create(f,MANAGER,"Synthetic overlapping term","2032-02-01","2032-04-01").andExpect(status().isCreated());
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_year where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from academic_term where school_id=?",f.school())).isEqualTo(4);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.term.created'",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from academic_class where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();
        }
    }
    @Test void reviewedExplicitTermsAppearInChronologicalYearCatalogueForStaff()throws Exception{
        var f=fixture(MANAGER);
        var before=stored(f);
        // The later term is deliberately entered first: the catalogue follows explicit dates.
        String autumn="Synthetic autumn term",spring="Synthetic spring term";
        String autumnStart="2032-09-01",autumnEnd="2032-12-15";
        String springStart="2032-02-01",springEnd="2032-06-30";
        review(f,MANAGER,autumn,autumnStart,autumnEnd).andExpect(status().isOk())
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW"));
        review(f,MANAGER,spring,springStart,springEnd).andExpect(status().isOk())
            .andExpect(jsonPath("$.observation").value("UNUSED_AT_REVIEW"));
        assertThat(stored(f)).isEqualTo(before);
        var autumnReceipt=create(f,MANAGER,autumn,autumnStart,autumnEnd).andExpect(status().isCreated())
            .andReturn().getResponse();
        var springReceipt=create(f,MANAGER,spring,springStart,springEnd).andExpect(status().isCreated())
            .andReturn().getResponse();
        String autumnId=json.readTree(autumnReceipt.getContentAsString()).path("id").asText();
        String springId=json.readTree(springReceipt.getContentAsString()).path("id").asText();
        assertThat(UUID.fromString(autumnId)).isNotEqualTo(UUID.fromString(springId));
        var afterCreation=stored(f);
        observe(f,MANAGER,autumn,autumnStart,autumnEnd).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(autumnId));
        observe(f,MANAGER,spring,springStart,springEnd).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(springId));
        mvc.perform(get(f.path()).with(auth(READER))).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$[0].id").value(id(4).toString()))
            .andExpect(jsonPath("$[1].id").value(springId))
            .andExpect(jsonPath("$[1].label").value(spring))
            .andExpect(jsonPath("$[1].startsOn").value(springStart))
            .andExpect(jsonPath("$[1].endsOn").value(springEnd))
            .andExpect(jsonPath("$[2].id").value(autumnId))
            .andExpect(jsonPath("$[2].label").value(autumn))
            .andExpect(jsonPath("$[2].startsOn").value(autumnStart))
            .andExpect(jsonPath("$[2].endsOn").value(autumnEnd));
        mvc.perform(get(f.path(UNKNOWN)).with(auth(READER))).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(id(5).toString()))
            .andExpect(jsonPath("$[0].startsOn").value(START))
            .andExpect(jsonPath("$[0].endsOn").value(END));
        assertThat(stored(f)).isEqualTo(afterCreation);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.term.created'",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from academic_year where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from academic_class where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from academic_subject where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();
        }
    }
    @Test void exactJointExistingGrantsNativeDateBoundsAndClosedInput()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        for(String actor:List.of(READER,MANAGE_ONLY)){
            review(f,actor,LABEL,START,END).andExpect(status().isForbidden()).andExpect(content().string(""));
            observe(f,actor,LABEL,START,END).andExpect(status().isForbidden());
        }
        create(f,READER,LABEL,START,END).andExpect(status().isForbidden());
        mvc.perform(post(f.path(id(99))+"/creation-review").with(auth(MANAGER)).contentType("application/json").content(input(LABEL,START,END)))
            .andExpect(status().isNotFound());
        mvc.perform(post(f.path(UNKNOWN)+"/creation-observation").with(auth(MANAGER)).contentType("application/json").content(input(LABEL,START,END)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(id(5).toString()));
        String path=f.path()+"/creation-review",valid=input(LABEL,START,END);
        for(String bad:List.of(valid.substring(0,valid.length()-1)+",\"label\":\"duplicate\"}",
            valid.substring(0,valid.length()-1)+",\"extra\":true}",valid+" {}",input(" ",START,END),
            input("X".repeat(101),START,END),input("Synthetic","2032-02-30",END),input("Synthetic","2032-3-1",END),
            input("Synthetic","2031-12-31",END),input("Synthetic",START,"2033-01-01"),input("Synthetic",START,"10000-01-01"),input("Synthetic","2032-04-01",END))){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        mvc.perform(post(path+"?label=ignored").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        mvc.perform(post(path).param("label","ignored").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        review(f,MANAGER,LABEL,"2032-01-01","2032-12-31").andExpect(status().isOk());
        assertThat(stored(f)).isEqualTo(before);
    }
    @Test void exactStoredObservationDoesNotDecideNewTermEligibility()throws Exception{
        var f=fixture(MANAGER);
        // Only disposable synthetic owner setup, not an application year-edit endpoint.
        try(var c=db()){
            exec(c,"update academic_year set ends_on=date '2032-10-01' where school_id=? and id=?",f.school(),YEAR);
        }
        var before=stored(f);
        observe(f,MANAGER,"Synthetic existing term","2032-01-01","2032-12-31").andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(id(4).toString()));
        review(f,MANAGER,LABEL,"2032-01-01","2032-12-31").andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);
    }
    @Test void realConcurrentNativeCreateAndReviewShareCatalogueWithoutReservation()throws Exception{
        var f=fixture(MANAGER);
        try(var blocker=db();var observer=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var writer=pool.submit(()->create(f,MANAGER,LABEL,START,END).andReturn().getResponse().getStatus());
            java.util.concurrent.Future<Integer> pending=null;
            try{
                await(observer,pid,"%insert into audit_event%",writer);
                long writerPid=count(observer,"select pid from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%insert into audit_event%'",pid);
                pending=pool.submit(()->review(f,MANAGER,LABEL,START,END).andReturn().getResponse().getStatus());
                await(observer,writerPid,"%academic_catalogue_lock%",pending);
            }finally{blocker.rollback();}
            assertThat(writer.get(30,TimeUnit.SECONDS)).isEqualTo(201);
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(409);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from academic_term where school_id=? and year_id=? and label=?",f.school(),YEAR,LABEL)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.term.created'",f.school())).isOne();
        }
    }
    @Test void actualCatalogueReadWriteAndAuditWaitLateCurrentLossRollsBackOrDenies()throws Exception{
        for(String gate:List.of("reviewKey","reviewYear","reviewRow","observeRow","writeYear","writeKey","writeRow","duplicateRow","auditManage","auditMember","auditSchool")){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.endsWith("Key")){
                    marker="%academic_catalogue_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:academic-catalogue:"+f.school());
                }else if(gate.startsWith("audit")){
                    marker="%insert into audit_event%";exec(blocker,"lock table audit_event in access exclusive mode");
                }else if(gate.endsWith("Year")){
                    marker="%from academic_year%";exec(blocker,"lock table academic_year in access exclusive mode");
                }else{
                    marker=gate.startsWith("review")||gate.startsWith("observe")?"%from academic_term%":"%insert into academic_term%";
                    exec(blocker,"lock table academic_term in access exclusive mode");
                }
                var pending=pool.submit(()->(gate.startsWith("review")?review(f,MANAGER,LABEL,START,END):
                    gate.startsWith("observe")?observe(f,MANAGER,"Synthetic existing term","2032-01-01","2032-12-31"):
                    create(f,MANAGER,gate.equals("duplicateRow")?"Synthetic existing term":LABEL,START,END)).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "auditMember"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "auditSchool"->exec(c,"update school set active=false where id=?",f.school());
                            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),gate.equals("observeRow")?"academics.read":"academics.manage");
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                if(gate.startsWith("review")||gate.startsWith("observe")){
                    assertThat(denied.getHeader("Cache-Control")).isEqualTo("no-store");assertThat(denied.getContentAsString()).isEmpty();
                }
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }
    private ResultActions review(Fixture f,String actor,String label,String start,String end)throws Exception{
        return mvc.perform(post(f.path()+"/creation-review").with(auth(actor)).contentType("application/json").content(input(label,start,end)));
    }
    private ResultActions observe(Fixture f,String actor,String label,String start,String end)throws Exception{
        return mvc.perform(post(f.path()+"/creation-observation").with(auth(actor)).contentType("application/json").content(input(label,start,end)));
    }
    private ResultActions create(Fixture f,String actor,String label,String start,String end)throws Exception{
        return mvc.perform(post(f.path()).with(auth(actor)).contentType("application/json").content(input(label,start,end)));
    }
    private String input(String label,String start,String end)throws Exception{return json.writeValueAsString(Map.of("label",label,"startsOn",start,"endsOn",end));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected term review wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),readerRole=UUID.randomUUID(),manageOnlyRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic term review','#164E63','UTC','en-IN',false)",school,"synth-term-review-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,MANAGE_ONLY);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic manage only')",school,role,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage'),(?,?,'academics.read'),(?,?,'academics.read'),(?,?,'academics.manage')",school,role,school,role,school,readerRole,school,manageOnlyRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole,school,MANAGE_ONLY,manageOnlyRole);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic academic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic other academic year',date '2032-01-01',date '2032-12-31')",school,UNKNOWN);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic existing class','A')",school,YEAR,KNOWN);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic existing term',date '2032-01-01',date '2032-12-31'),(?,?,?,'Synthetic new term',date '2032-03-01',date '2032-03-01')",school,YEAR,id(4),school,UNKNOWN,id(5));
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYN','Synthetic subject')",school,YEAR,id(6));
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("academic_year","academic_term","academic_subject","academic_class","student_placement","class_staff","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a17a0000-0000-4000-8000-%012d".formatted(n));}
}
