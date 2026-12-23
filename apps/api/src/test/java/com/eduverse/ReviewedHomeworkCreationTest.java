package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.LinkedHashMap;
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
@Import(ReviewedHomeworkCreationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedHomeworkCreationTest {
    static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SIBLING=id(4),SUBJECT=id(5),DRAFT=id(6),FIRST=id(7),DRAFT_LATER=id(8),SECOND=id(9),UNKNOWN=id(10);
    static final String MANAGER="synthetic-homework-reviewed-create-manager",PEER="synthetic-homework-reviewed-create-peer",
        TEACHER="synthetic-homework-reviewed-create-teacher",READER="synthetic-homework-reviewed-create-reader",UNASSIGNED="synthetic-homework-reviewed-create-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic homework reviewed create identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS;}
    }

    record Review(Fixture f,String actor,UUID operation,String fingerprint,String title,String instructions){
        String path(){return f.root()+"/homework/reviewed-creation";}
        HomeworkCreationScope scope(){return new HomeworkCreationScope(f.school(),YEAR,CLASS);}
        UUID id(){return ReviewedHomeworkCreationService.homeworkId(actor,scope(),operation);}
        UUID audit(){return ReviewedHomeworkCreationService.auditId(actor,scope(),operation);}
    }

    @Test void exactReviewHistoricalReceiptAndCanonicalContentSurviveLaterPublicationAndTermChange()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        var review=review(f,MANAGER);
        assertThat(stored(f)).isEqualTo(before);
        readReceipt(review,MANAGER).andExpect(status().isNotFound());
        confirm(review,review.title(),review.instructions(),review.fingerprint()).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.homeworkId").value(review.id().toString()));
        var receipt=readReceipt(review,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.intentFingerprint").value(review.fingerprint())).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(receipt.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("schoolId","yearId","classId","operationId","homeworkId","intentFingerprint");
        assertThat(receipt.getContentAsString()).doesNotContain(review.title(),review.instructions(),MANAGER);
        assertThat(review.id().version()).isEqualTo(8);
        readReceipt(review,TEACHER).andExpect(status().isNotFound());readReceipt(review,READER).andExpect(status().isForbidden());
        mvc.perform(get(peer.root()+"/homework/reviewed-creation/receipts/"+review.operation()).with(auth(MANAGER))).andExpect(status().isForbidden());
        var committed=stored(f);
        confirm(review,"Different private title",review.instructions(),fingerprint(review,"Different private title",review.instructions()))
            .andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(committed);
        mvc.perform(put(f.root()+"/homework/"+review.id()+"/publication").with(auth(MANAGER))
            .contentType("application/json").content("{\"published\":true,\"expectedRevision\":0}")).andExpect(status().isOk());
        try(var c=db()){
            exec(c,"update academic_term set ends_on=date '2032-05-31' where school_id=? and year_id=? and id=?",f.school(),YEAR,TERM);
            assertThat(count(c,"select count(*) from class_homework where school_id=? and id=? and published and revision=1",f.school(),review.id())).isEqualTo(1);
        }
        var published=stored(f);
        confirm(review,review.title(),review.instructions(),review.fingerprint()).andExpect(status().isOk())
            .andExpect(jsonPath("$.intentFingerprint").value(review.fingerprint()));
        readReceipt(review,MANAGER).andExpect(status().isOk()).andExpect(jsonPath("$.homeworkId").value(review.id().toString()));
        assertThat(stored(f)).isEqualTo(published);assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and id=? and action='academic.homework.created' and actor_subject=? and resource_id=? and target_resource_id=?",f.school(),review.audit(),MANAGER,review.id(),CLASS)).isEqualTo(1);
            exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.managerRole());
        }
        readReceipt(review,MANAGER).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(published);
    }

    @Test void twoActualOperationLockWaitersCreateOneDraftAndOneAuditWhileLegacyDuplicateTitlesRemainValid()throws Exception{
        var f=fixture(MANAGER);var review=review(f,TEACHER);var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newFixedThreadPool(2)){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:homework-creation-operation:"+review.id());
            var a=pool.submit(()->confirm(review,review.title(),review.instructions(),review.fingerprint()).andReturn().getResponse().getStatus());
            var b=pool.submit(()->confirm(review,review.title(),review.instructions(),review.fingerprint()).andReturn().getResponse().getStatus());
            try{
                await(observer,pid,"%homework_creation_lock%",2,a,b);
            }finally{blocker.rollback();}
            assertThat(List.of(a.get(30,TimeUnit.SECONDS),b.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,200);
        }
        assertThat(stored(f)).isNotEqualTo(before);
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_homework where school_id=? and id=? and not published and revision=0",f.school(),review.id())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.homework.created'",f.school())).isEqualTo(1);
        }
        for(int i=0;i<2;i++){
            var result=mvc.perform(post(f.root()+"/homework").with(auth(TEACHER)).contentType("application/json")
                .content(json.writeValueAsString(input(review.title(),review.instructions()))))
                .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
            assertThat(UUID.fromString(json.readTree(result.getContentAsString()).path("id").asText()).version()).isEqualTo(4);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_homework where school_id=? and title=? and instructions=?",f.school(),review.title(),review.instructions())).isEqualTo(3);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.homework.created'",f.school())).isEqualTo(3);
        }
    }

    @Test void realLateNativeAuditMarkerInsertionWaitReprovesCurrentScopeAndRollsBack()throws Exception{
        for(String loss:List.of("manage","member","assignment")){
            var f=fixture(MANAGER);var review=review(f,TEACHER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                // INSERT marker in an uncommitted transaction: invisible to
                // prior SELECT; native exact PK INSERT must genuinely wait.
                exec(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'academic.homework.created',?,?)",
                    review.audit(),f.school(),TEACHER,review.id(),CLASS);
                var pending=pool.submit(()->confirm(review,review.title(),review.instructions(),review.fingerprint()).andReturn().getResponse().getStatus());
                try{
                    await(observer,pid,"%insert into audit_event%",1,pending);
                    try(var c=db()){
                        switch(loss){
                            case "manage" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.assignments.manage'",f.school(),f.teacherRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                            case "assignment" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,TEACHER);
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            assertThat(stored(f)).isEqualTo(before);
            try(var c=db()){
                assertThat(count(c,"select count(*) from class_homework where school_id=? and id=?",f.school(),review.id())).isZero();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and id=?",f.school(),review.audit())).isZero();
            }
        }
    }

    @Test void partialAndWrongMarkerConflictsWithoutNewRowsAndStrictReviewWire()throws Exception{
        var f=fixture(MANAGER);
        for(boolean row:List.of(false,true)){
            var review=review(f,MANAGER);
            try(var c=db()){
                if(row)exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on) values (?,?,?,?,?,?,?,?,date '2032-06-01')",
                    f.school(),YEAR,CLASS,TERM,SUBJECT,review.id(),review.title(),review.instructions());
                else exec(c,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'academic.homework.created',?,?)",
                    review.audit(),f.school(),MANAGER,review.id(),CLASS);
            }
            var before=stored(f);
            confirm(review,review.title(),review.instructions(),review.fingerprint()).andExpect(status().isConflict());
            readReceipt(review,MANAGER).andExpect(status().isConflict());
            assertThat(stored(f)).isEqualTo(before);
        }
        var wrong=review(f,MANAGER);
        try(var c=db()){
            exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on) values (?,?,?,?,?,?,?,?,date '2032-06-01')",
                f.school(),YEAR,CLASS,TERM,SUBJECT,wrong.id(),wrong.title(),wrong.instructions());
            exec(c,"insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id) values (?,?,?,'academic.homework.published',?,?)",
                wrong.audit(),f.school(),MANAGER,wrong.id(),CLASS);
        }
        var before=stored(f);
        confirm(wrong,wrong.title(),wrong.instructions(),wrong.fingerprint()).andExpect(status().isConflict());
        readReceipt(wrong,MANAGER).andExpect(status().isConflict());
        String path=f.root()+"/homework/reviewed-creation/review";
        String valid=json.writeValueAsString(input("Synthetic private draft","Synthetic private instructions"));
        for(String body:List.of(valid.substring(0,valid.length()-1)+",\"title\":\"duplicate\"}",valid.substring(0,valid.length()-1)+",\"extra\":\"unknown\"}",
                valid.replace("2032-06-01","2032-02-30"),valid.replace("Synthetic private draft","\\u0000"),valid+" {}")){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(body)).andExpect(status().isBadRequest());
        }
        mvc.perform(post(path+"?unknown=1").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        mvc.perform(post(path).with(auth(READER)).contentType("application/json").content(valid)).andExpect(status().isForbidden());
        mvc.perform(get(wrong.path()+"/receipts/"+wrong.operation()).param("extra","1").with(auth(MANAGER))).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);
    }

    private Review review(Fixture f,String actor)throws Exception{
        var response=mvc.perform(post(f.root()+"/homework/reviewed-creation/review").with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(input("  Synthetic private draft  ","  Synthetic private instructions  "))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.termId").value(TERM.toString()))
            .andExpect(jsonPath("$.subjectId").value(SUBJECT.toString())).andExpect(jsonPath("$.dueOn").value("2032-06-01"))
            .andExpect(jsonPath("$.termStartsOn").value("2032-01-01")).andExpect(jsonPath("$.termEndsOn").value("2032-12-31"))
            .andExpect(jsonPath("$.title").value("Synthetic private draft")).andExpect(jsonPath("$.instructions").value("Synthetic private instructions"))
            .andReturn().getResponse();
        var body=json.readTree(response.getContentAsString());
        var result=new Review(f,actor,UUID.fromString(body.path("operationId").asText()),body.path("expectedFingerprint").asText(),
            body.path("title").asText(),body.path("instructions").asText());
        assertThat(result.operation().version()).isEqualTo(4);
        assertThat(result.fingerprint()).isEqualTo(fingerprint(result,result.title(),result.instructions()));
        return result;
    }
    private ResultActions confirm(Review review,String title,String instructions,String fingerprint)throws Exception{
        var body=input(title,instructions);body.put("operationId",review.operation().toString());body.put("expectedFingerprint",fingerprint);
        return mvc.perform(post(review.path()+"/confirm").with(auth(review.actor())).contentType("application/json").content(json.writeValueAsString(body)));
    }
    private ResultActions readReceipt(Review review,String actor)throws Exception{
        return mvc.perform(get(review.path()+"/receipts/"+review.operation()).with(auth(actor)));
    }
    private static LinkedHashMap<String,String> input(String title,String instructions){
        return new LinkedHashMap<>(Map.of("termId",TERM.toString(),"subjectId",SUBJECT.toString(),"title",title,"instructions",instructions,"dueOn","2032-06-01"));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static String fingerprint(Review review,String title,String instructions)throws Exception{
        var digest=MessageDigest.getInstance("SHA-256");
        for(String value:List.of("eduverse:homework-creation-intent-v1",review.actor(),review.f().school().toString(),YEAR.toString(),CLASS.toString(),
            review.operation().toString(),TERM.toString(),SUBJECT.toString(),"2032-06-01",title.strip(),instructions.strip())){
            byte[] bytes=value.getBytes(StandardCharsets.UTF_8);digest.update(ByteBuffer.allocate(4).putInt(bytes.length).array());digest.update(bytes);
        }
        return HexFormat.of().formatHex(digest.digest());
    }
    private static void await(Connection observer,long blocker,String marker,int expected,java.util.concurrent.Future<?>... pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)<expected){
            if(java.util.Arrays.stream(pending).anyMatch(java.util.concurrent.Future::isDone)||System.nanoTime()>=deadline)
                throw new AssertionError("No expected reviewed homework wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework reviewed create','#164E63','UTC','en-IN',false)",school,"synth-reviewed-hw-"+school);
            UUID mr=grant(c,school,manager,"academics.manage","academics.assignments.manage","academics.assignments.read");
            UUID tr=grant(c,school,TEACHER,"academics.assignments.manage");
            grant(c,school,READER,"academics.read","academics.assignments.read");
            grant(c,school,UNASSIGNED,"academics.assignments.manage");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,TEACHER);
            for(UUID item:List.of(DRAFT,FIRST,DRAFT_LATER,SECOND)){
                boolean published=!item.equals(DRAFT)&&!item.equals(DRAFT_LATER);
                exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision) values (?,?,?,?,?,?,?,?,date '2032-01-15',?,?)",
                    school,YEAR,CLASS,TERM,SUBJECT,item,published?"Synthetic published":"Synthetic unpublished private text","Synthetic instructions",published,published?1:0);
            }
            c.commit();return new Fixture(school,mr,tr,manager);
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
            for(String table:List.of("class_homework","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1700000-0000-4000-8000-%012d".formatted(n));}
}
