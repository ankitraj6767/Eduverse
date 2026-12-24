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
@Import(LibraryCopyCreateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LibraryCopyCreateAuthorityTest {
    private static final UUID BOOK=id(1),OTHER=id(2),COPY=id(3),OTHER_COPY=id(4),LOAN=id(5),LEARNER=id(6),ARCHIVED=id(7),RESERVATION=id(8),BLOCKER_COPY=id(9),MISSING=id(10);
    private static final String MANAGER="synthetic-add-copy-manager",PEER="synthetic-add-copy-peer",READER="synthetic-add-copy-reader",CIRC="synthetic-add-copy-circulation";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic copy identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID readerRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/library/books";}
    }

    @Test void exactRecordedCopyReceiptAndConflictsPreserveTitlesLoansAndReservations()throws Exception{
        for(boolean reservations:List.of(false,true)){
            var f=fixture(MANAGER,reservations);var peer=fixture(PEER,reservations);
            var before=stored(f);var peerBefore=stored(peer);
            add(f,READER,BOOK,"new-copy").andExpect(status().isForbidden());
            add(peer,MANAGER,BOOK,"new-copy").andExpect(status().isForbidden());
            add(f,MANAGER,ARCHIVED,"new-copy").andExpect(status().isConflict());
            add(f,MANAGER,MISSING,"new-copy").andExpect(status().isNotFound());
            add(f,MANAGER,BOOK,"invalid code").andExpect(status().isBadRequest());
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            var result=add(f,MANAGER,BOOK,"  new-copy.01  ").andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith("application/json"))
                .andExpect(jsonPath("$.length()").value(4))
                .andExpect(jsonPath("$.accessionCode").value("NEW-COPY.01"))
                .andExpect(jsonPath("$.status").value("ACTIVE"))
                .andExpect(jsonPath("$.revision").value(0)).andReturn().getResponse();
            UUID created=UUID.fromString(json.readTree(result.getContentAsString()).get("id").asText());
            assertThat(created.version()).isEqualTo(4);
            // The canonical accession is school-wide unique, even under a different title.
            add(f,MANAGER,OTHER,"new-copy.01").andExpect(status().isConflict());
            add(f,MANAGER,OTHER,"recorded-copy.02").andExpect(status().isCreated())
                .andExpect(jsonPath("$.status").value("ACTIVE")).andExpect(jsonPath("$.revision").value(0));
            try(var c=db()){
                assertThat(count(c,"select count(*) from library_copy where school_id=? and book_id=? and id=? and accession_code='NEW-COPY.01' and status='ACTIVE' and revision=0",f.school(),BOOK,created)).isOne();
                assertThat(count(c,"select count(*) from library_copy where school_id=? and book_id=? and accession_code='RECORDED-COPY.02' and status='ACTIVE' and revision=0",f.school(),OTHER)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='library.copy.added'",f.school(),created,MANAGER)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and action='library.copy.added'",f.school())).isEqualTo(2);
            }
            var after=stored(f);
            assertThat(after.get(0)).isEqualTo(before.get(0));assertThat(after.get(2)).isEqualTo(before.get(2));
            assertThat(after.get(3)).isEqualTo(before.get(3));assertThat(stored(peer)).isEqualTo(peerBefore);
            // This confirms application metadata only; no physical stock assertion.
            mvc.perform(post(f.path()+"/"+BOOK+"/copies/lookup").with(auth(READER))
                .contentType("application/json").content("{\"accessionCode\":\"NEW-COPY.01\"}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.bookId").value(BOOK.toString()))
                .andExpect(jsonPath("$.accessionCode").value("NEW-COPY.01"));
        }
    }

    @Test void actualBookMissingUniqueAndAuditWaitsReproveCurrentAuthorityAndRollback()throws Exception{
        for(String gate:List.of("bookShared","bookExclusive","missing","insert","duplicate","auditRole","auditMember","auditSchool","auditModule","reservationKey")){
            boolean reservations=!gate.equals("bookShared");
            var f=fixture(MANAGER,reservations);var peer=fixture(PEER,reservations);
            var before=stored(f);var peerBefore=stored(peer);
            UUID selected=gate.equals("missing")?MISSING:BOOK;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                switch(gate){
                    case "bookShared","bookExclusive" -> {
                        marker="%from library_book%for %";
                        exec(blocker,"select id from library_book where school_id=? and id=? for update",f.school(),BOOK);
                    }
                    case "missing" -> {
                        marker="%from library_book%for %";
                        exec(blocker,"lock table library_book in access exclusive mode");
                    }
                    case "insert" -> {
                        marker="%insert into library_copy%";
                        exec(blocker,"lock table library_copy in access exclusive mode");
                    }
                    case "duplicate" -> {
                        marker="%insert into library_copy%";
                        exec(blocker,"insert into library_copy(school_id,book_id,id,accession_code) values (?,?,?,'LATE-COPY')",f.school(),OTHER,BLOCKER_COPY);
                    }
                    case "reservationKey" -> {
                        marker="%module_lock%";
                        exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library_reservations");
                    }
                    default -> {
                        marker="%insert into audit_event%";
                        exec(blocker,"lock table audit_event in access exclusive mode");
                    }
                }
                var pending=pool.submit(()->add(f,MANAGER,selected,"late-copy").andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "auditMember"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "auditSchool"->exec(c,"update school set active=false where id=?",f.school());
                            case "auditModule"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='library'",f.school());
                            default->revoke(c,f);
                        }
                    }
                    if(gate.equals("duplicate"))blocker.commit();
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).as(gate).isEqualTo("no-cache, no-store, max-age=0, must-revalidate");
                assertThat(denied.getContentAsString()).doesNotContain("LATE-COPY","late-copy");
            }
            if(gate.equals("duplicate")){
                // Only the independent, committed duplicate row may survive.
                try(var c=db()){
                    assertThat(count(c,"select count(*) from library_copy where school_id=? and book_id=? and id=? and accession_code='LATE-COPY'",f.school(),OTHER,BLOCKER_COPY)).isOne();
                    assertThat(count(c,"select count(*) from library_copy where school_id=? and book_id=? and accession_code='LATE-COPY'",f.school(),BOOK)).isZero();
                    exec(c,"delete from library_copy where school_id=? and book_id=? and id=?",f.school(),OTHER,BLOCKER_COPY);
                }
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void deniedCallerDoesNotWaitBehindModuleWriter()throws Exception{
        var f=fixture(MANAGER,true);var before=stored(f);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library");
            try{
                var pending=pool.submit(()->add(f,READER,BOOK,"late-copy").andReturn().getResponse());
                assertThat(pending.get(10,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    private ResultActions add(Fixture f,String actor,UUID book,String accession)throws Exception{
        return mvc.perform(post(f.path()+"/"+book+"/copies").with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("accessionCode",accession))));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void revoke(Connection c,Fixture f)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='library.manage'",f.school(),f.managerRole());
    }
    private static Fixture fixture(String manager,boolean reservations)throws Exception{
        UUID school=UUID.randomUUID(),managerRole=UUID.randomUUID(),readerRole=UUID.randomUUID(),circRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic recorded copies','#164E63','UTC','en-IN',false)",school,"synth-add-copy-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library',true,1),(?,'library_reservations',?,1)",school,school,reservations);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,CIRC);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic circulation')",school,managerRole,school,readerRole,school,circRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'library.manage'),(?,?,'library.read'),(?,?,'library.loans.manage')",school,managerRole,school,readerRole,school,circRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,managerRole,school,READER,readerRole,school,CIRC,circRole);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-TITLE','Synthetic learner')",school,LEARNER);
            exec(c,"insert into library_book(school_id,id,title,author,isbn,state) values (?,?,'Synthetic title','Synthetic author','9780306406157','DRAFT'),(?,?,'Synthetic other title',null,null,'PUBLISHED')",school,BOOK,school,OTHER);
            exec(c,"insert into library_book(school_id,id,title,state) values (?,?,'Synthetic archived title','ARCHIVED')",school,ARCHIVED);
            exec(c,"insert into library_copy(school_id,book_id,id,accession_code) values (?,?,?,'TITLE-ONE'),(?,?,?,'TITLE-TWO')",school,BOOK,COPY,school,OTHER,OTHER_COPY);
            exec(c,"insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on) values (?,?,?,?,?,?,current_date-1,current_date+1)",school,LOAN,OTHER,OTHER_COPY,LEARNER,LOAN);
            exec(c,"insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,ordinal,requested_at,expires_at,expires_on,state,revision,fulfilled_loan_id) values (?,?,?,?,?,clock_timestamp(),?,1,clock_timestamp(),clock_timestamp()+interval '1 day',current_date+1,'FULFILLED',1,?)",school,OTHER,RESERVATION,LEARNER,manager,RESERVATION,LOAN);
            c.commit();return new Fixture(school,managerRole,readerRole,manager);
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected copy wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a76d0000-0000-4000-8000-%012d".formatted(n));}
}
