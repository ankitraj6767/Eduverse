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
@Import(LibraryDraftReplacementTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LibraryDraftReplacementTest {
    private static final UUID BOOK=id(1),COPY_HISTORY=id(2),RESERVATION_HISTORY=id(3),PUBLISHED=id(4),FORMER=id(5),PEER_BOOK=id(6),LEARNER=id(7),COPY=id(8),RESERVATION=id(9),MISSING=id(10);
    private static final String MANAGER="synthetic-correct-title-manager",PEER="synthetic-correct-title-peer",READER="synthetic-correct-title-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic identities only");};}}
    record Fixture(UUID school,UUID role,String manager){
        String path(UUID book){return "/api/v1/schools/"+school+"/library/books/"+book;}
    }
    private static final String BODY="""
        {"expectedRevision":0,"expectedTitle":"Synthetic original","expectedAuthor":"Synthetic author","expectedIsbn":"9780306406157",
         "title":"  Corrected title  ","author":null,"isbn":"9780134685991"}
        """;

    @Test void exactReplacementPreservesOriginalAndRecordsOnlyNewDraftAndPairedAudit()throws Exception{
        for(boolean reservations:List.of(true,false)){
            var f=fixture(MANAGER,reservations);var peer=fixture(PEER,reservations);
            var before=stored(f);var peerBefore=stored(peer);
            review(f,READER,BOOK).andExpect(status().isForbidden());
            replace(f,READER,BOOK,BODY).andExpect(status().isForbidden());
            replace(peer,MANAGER,BOOK,BODY).andExpect(status().isForbidden());
            review(f,MANAGER,MISSING).andExpect(status().isNotFound());
            replace(f,MANAGER,MISSING,BODY).andExpect(status().isNotFound());
            for(UUID id:List.of(COPY_HISTORY,RESERVATION_HISTORY,PUBLISHED,FORMER)){
                review(f,MANAGER,id).andExpect(status().isConflict());
                replace(f,MANAGER,id,BODY).andExpect(status().isConflict());
            }
            for(String malformed:List.of(BODY.replace("\"expectedRevision\":0","\"expectedRevision\":-0"),
                BODY.replace("\"expectedRevision\":0","\"expectedRevision\":\"0\""),
                BODY.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"expectedRevision\":0"),
                BODY.replace("\"author\":null","\"author\":null,\"copies\":0"),
                BODY.replace("9780134685991","invalid"),BODY.replace("9780134685991",""),
                BODY.replace("9780134685991"," "),BODY.replace("9780134685991","\\t"),BODY+" {}")){
                replace(f,MANAGER,BOOK,malformed).andExpect(status().isBadRequest());
            }
            replace(f,MANAGER,BOOK,BODY.replace("Synthetic original","Wrong source")).andExpect(status().isConflict());
            replace(f,MANAGER,BOOK,BODY.replace("  Corrected title  ","Synthetic original")
                .replace("\"author\":null","\"author\":\"Synthetic author\"").replace("9780134685991","9780306406157")).andExpect(status().isConflict());
            replace(f,MANAGER,BOOK,BODY.replace("9780134685991","0-306-40615-2")).andExpect(status().isConflict());
            replace(f,MANAGER,BOOK,BODY.replace("9780134685991","9780321125217")).andExpect(status().isConflict());
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            review(f,MANAGER,BOOK).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.originalId").value(BOOK.toString()))
                .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.original.title").value("Synthetic original"));
            var result=replace(f,MANAGER,BOOK,BODY).andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.schoolId").value(f.school().toString()))
                .andExpect(jsonPath("$.originalId").value(BOOK.toString())).andExpect(jsonPath("$.originalRevision").value(1))
                .andExpect(jsonPath("$.replacementRevision").value(0)).andExpect(jsonPath("$.original.title").value("Synthetic original"))
                .andExpect(jsonPath("$.replacement.title").value("Corrected title"))
                .andExpect(jsonPath("$.replacement.isbn").value("9780134685991")).andReturn().getResponse();
            var receipt=json.readTree(result.getContentAsByteArray());
            UUID newId=UUID.fromString(receipt.get("replacementId").asText());
            assertThat(newId.version()).isEqualTo(4);assertThat(receipt.at("/replacement/author").isNull()).isTrue();
            try(var c=db()){
                assertThat(count(c,"select count(*) from library_book where school_id=? and id=? and title='Synthetic original' and author='Synthetic author' and isbn='9780306406157' and state='ARCHIVED' and revision=1",f.school(),BOOK)).isOne();
                assertThat(count(c,"select count(*) from library_book where school_id=? and id=? and title='Corrected title' and author is null and isbn='9780134685991' and state='DRAFT' and revision=0",f.school(),newId)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='library.book.archived' and resource_id=? and target_resource_id=?",f.school(),MANAGER,BOOK,newId)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='library.book.created' and resource_id=? and target_resource_id=?",f.school(),MANAGER,newId,BOOK)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(2);
            }
            replace(f,MANAGER,BOOK,BODY).andExpect(status().isConflict());
            review(f,MANAGER,BOOK).andExpect(status().isConflict());
            mvc.perform(post(f.path(BOOK)+"/copies").with(auth(MANAGER)).contentType("application/json")
                .content("{\"accessionCode\":\"AFTER-CORRECTION\"}")).andExpect(status().isConflict());
            var after=stored(f);assertThat(after.subList(1,4)).isEqualTo(before.subList(1,4));
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void explicitlyNullIsbnAndAlreadyNullOriginalRemainSeparateMetadataChoices()throws Exception{
        var f=fixture(MANAGER,true);
        var body=BODY.replace("\"expectedIsbn\":\"9780306406157\"","\"expectedIsbn\":null")
            .replace("\"isbn\":\"9780134685991\"","\"isbn\":null");
        var receipt=replace(f,MANAGER,RESERVATION_HISTORY,body).andExpect(status().isConflict());
        assertThat(receipt.andReturn().getResponse().getStatus()).isEqualTo(409);
        // New empty title with a null ISBN; do not repurpose other recorded history.
        UUID empty=id(12);
        try(var c=db()){exec(c,"insert into library_book(school_id,id,title,author) values (?,?,'Synthetic original','Synthetic author')",f.school(),empty);}
        var result=replace(f,MANAGER,empty,body).andExpect(status().isCreated()).andReturn().getResponse();
        assertThat(json.readTree(result.getContentAsByteArray()).at("/replacement/isbn").isNull()).isTrue();
        var explicit=BODY.replace("\"isbn\":\"9780134685991\"","\"isbn\":null");
        var result2=replace(f,MANAGER,BOOK,explicit).andExpect(status().isCreated()).andReturn().getResponse();
        assertThat(json.readTree(result2.getContentAsByteArray()).at("/replacement/isbn").isNull()).isTrue();
        try(var c=db()){
            assertThat(count(c,"select count(*) from library_book where school_id=? and id=? and isbn='9780306406157' and state='ARCHIVED'",f.school(),BOOK)).isOne();
        }
    }
    @Test void concurrentCopyInsertionIsObservedAfterExactBookLockBeforeAnyArchive()throws Exception{
        for(boolean reservations:List.of(false,true)){
            var f=fixture(MANAGER,reservations);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"select id from library_book where school_id=? and id=? for update",f.school(),BOOK);
                exec(blocker,"insert into library_copy(school_id,book_id,id,accession_code) values (?,?,?,'CONCURRENT-COPY')",f.school(),BOOK,UUID.randomUUID());
                var pending=pool.submit(()->replace(f,MANAGER,BOOK,BODY).andReturn().getResponse());
                try{await(observer,pid,"%from library_book%for update%",pending);blocker.commit();}
                finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(409);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from library_book where school_id=? and id=? and state='DRAFT' and revision=0",f.school(),BOOK)).isOne();
                assertThat(count(c,"select count(*) from library_copy where school_id=? and book_id=? and accession_code='CONCURRENT-COPY'",f.school(),BOOK)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            }
        }
    }
    @Test void concurrentReplacementAndReplayCannotProduceSecondDraft()throws Exception{
        var f=fixture(MANAGER,true);
        try(var pool=Executors.newFixedThreadPool(2)){
            var start=new java.util.concurrent.CountDownLatch(1);
            var a=pool.submit(()->{start.await(5,TimeUnit.SECONDS);return replace(f,MANAGER,BOOK,BODY).andReturn().getResponse().getStatus();});
            var b=pool.submit(()->{start.await(5,TimeUnit.SECONDS);return replace(f,MANAGER,BOOK,BODY).andReturn().getResponse().getStatus();});
            start.countDown();
            assertThat(List.of(a.get(30,TimeUnit.SECONDS),b.get(30,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from library_book where school_id=? and title='Corrected title'",f.school())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(2);
        }
    }
    @Test void actualBookAndAuditWaitsReproveCurrentGrantAndRollbackBothTitles()throws Exception{
        for(String mode:List.of("review","book","auditRole","auditMember","auditModule","reservationKey")){
            var f=fixture(MANAGER,true);var peer=fixture(PEER,true);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(mode.equals("review")||mode.equals("book")){
                    exec(blocker,"select id from library_book where school_id=? and id=? for update",f.school(),BOOK);
                    marker="%from library_book%for update%";
                }else if(mode.equals("reservationKey")){
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library_reservations");
                    marker="%module_lock%";
                }else{
                    exec(blocker,"lock table audit_event in access exclusive mode");marker="%insert into audit_event%";
                }
                var pending=pool.submit(()->(mode.equals("review")?review(f,MANAGER,BOOK):replace(f,MANAGER,BOOK,BODY)).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var other=db()){
                        if(mode.equals("auditMember"))exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                        else if(mode.equals("auditModule"))exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='library'",f.school());
                        else exec(other,"delete from role_permission where school_id=? and role_id=? and permission='library.manage'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(mode).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic original","Corrected title","replacementId");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions review(Fixture f,String actor,UUID book)throws Exception{
        return mvc.perform(get(f.path(book)+"/draft-replacement-review").with(auth(actor)));
    }
    private ResultActions replace(Fixture f,String actor,UUID book,String input)throws Exception{
        return mvc.perform(post(f.path(book)+"/reviewed-draft-replacement").with(auth(actor)).contentType("application/json").content(input));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String manager,boolean reservations)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),reader=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic correction','#164E63','UTC','en-IN',false)",school,"synth-title-correction-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library',true,1),(?,'library_reservations',?,1)",school,school,reservations);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,manager,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'library.manage'),(?,?,'library.read')",school,role,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,manager,role,school,READER,reader);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-CORRECTION','Synthetic learner')",school,LEARNER);
            for(UUID book:List.of(BOOK,COPY_HISTORY,RESERVATION_HISTORY,PUBLISHED,FORMER,PEER_BOOK)){
                exec(c,"insert into library_book(school_id,id,title,author,isbn,state,revision) values (?,?,'Synthetic original','Synthetic author',?,?,?)",
                    school,book,book.equals(BOOK)?"9780306406157":book.equals(PEER_BOOK)?"9780321125217":null,book.equals(PUBLISHED)?"PUBLISHED":"DRAFT",book.equals(FORMER)?2:0);
            }
            exec(c,"insert into library_copy(school_id,book_id,id,accession_code,status,revision) values (?,?,?,'RETIRED-COPY','RETIRED',1)",school,COPY_HISTORY,COPY);
            exec(c,"insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on,returned_on,returned_at) values (?,?,?,?,?,?,current_date-3,current_date-1,current_date-1,clock_timestamp())",school,id(11),COPY_HISTORY,COPY,LEARNER,id(11));
            exec(c,"insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,ordinal,requested_at,expires_at,expires_on,state,revision) values (?,?,?,?,?,clock_timestamp(),?,1,clock_timestamp(),clock_timestamp()+interval '1 day',current_date+1,'CANCELLED',1)",school,RESERVATION_HISTORY,RESERVATION,LEARNER,manager,RESERVATION);
            c.commit();return new Fixture(school,role,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("library_book","library_copy","library_loan","library_reservation","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected replacement wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a77d0000-0000-4000-8000-%012d".formatted(n));}
}
