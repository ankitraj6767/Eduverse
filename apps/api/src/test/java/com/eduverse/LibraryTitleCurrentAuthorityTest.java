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
@Import(LibraryTitleCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class LibraryTitleCurrentAuthorityTest {
    private static final UUID BOOK=id(1),OTHER=id(2),COPY=id(3),OTHER_COPY=id(4),LOAN=id(5),LEARNER=id(6),UNKNOWN=id(7);
    private static final String MANAGER="synthetic-title-manager",PEER="synthetic-title-peer",READER="synthetic-title-reader",CIRC="synthetic-title-circulation";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic title identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID readerRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/library/books";}
    }

    @Test void readOrManageAndExistingTitleCasKeepMetadataCopiesLoansAndLegacyTransitions()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        list(f,MANAGER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(2));
        list(f,READER).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        var point=read(f,MANAGER,BOOK).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.title").value("Synthetic title")).andExpect(jsonPath("$.author").value("Synthetic author"))
            .andExpect(jsonPath("$.isbn").value("9780306406157")).andExpect(jsonPath("$.state").value("DRAFT"))
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.activeCopies").value(1))
            .andExpect(jsonPath("$.availableCopies").value(1)).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(point.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","title","author","isbn","state","revision","activeCopies","availableCopies");
        read(f,READER,BOOK).andExpect(status().isOk());
        read(f,MANAGER,UNKNOWN).andExpect(status().isNotFound());
        read(f,CIRC,BOOK).andExpect(status().isForbidden());
        read(peer,MANAGER,BOOK).andExpect(status().isForbidden());
        save(f,READER,BOOK,0,"PUBLISHED").andExpect(status().isForbidden());
        save(peer,MANAGER,BOOK,0,"PUBLISHED").andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);

        save(f,MANAGER,BOOK,0,"PUBLISHED").andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("PUBLISHED")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.title").value("Synthetic title")).andExpect(jsonPath("$.author").value("Synthetic author"))
            .andExpect(jsonPath("$.isbn").value("9780306406157")).andExpect(jsonPath("$.activeCopies").value(1));
        var changed=stored(f);
        save(f,MANAGER,BOOK,0,"DRAFT").andExpect(status().isConflict());
        save(f,MANAGER,BOOK,1,"PUBLISHED").andExpect(status().isConflict());
        save(f,MANAGER,OTHER,0,"ARCHIVED").andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(changed);
        save(f,MANAGER,BOOK,1,"DRAFT").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        save(f,MANAGER,BOOK,2,"ARCHIVED").andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        save(f,MANAGER,BOOK,3,"PUBLISHED").andExpect(status().isConflict());
        read(f,READER,BOOK).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("ARCHIVED"));
        var finalState=stored(f);
        assertThat(finalState.get(1)).isEqualTo(before.get(1));
        assertThat(finalState.get(2)).isEqualTo(before.get(2));
        assertThat(stored(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action like 'library.book.%'",f.school(),BOOK)).isEqualTo(3);
            assertThat(count(c,"select count(*) from library_book where school_id=? and id=? and title='Synthetic title' and author='Synthetic author' and isbn='9780306406157'",f.school(),BOOK)).isOne();
        }
    }

    @Test void actualModuleAndCatalogReadWaitDenyLateAuthorityEvenForMissingPoint()throws Exception{
        for(String gate:List.of("key","list","point","absent")){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("key")){
                    marker="%module_lock%";
                    exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library");
                }else{
                    marker="%from library_book b%";
                    exec(blocker,"lock table library_copy in access exclusive mode");
                }
                String actor=gate.equals("list")?READER:MANAGER;
                var pending=pool.submit(()->(gate.equals("list")?list(f,actor):
                    read(f,actor,gate.equals("absent")?UNKNOWN:BOOK)).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "list"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='library.read'",f.school(),f.readerRole());
                            case "point"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "absent"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='library'",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic title","9780306406157");
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void realRowArchiveLoanAuditAndReadbackWaitsRequireCurrentAuthorityAndRollback()throws Exception{
        for(String gate:List.of("row","archiveLoan","auditRole","auditMember","auditModule","auditSchool","readback")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                switch(gate){
                    case "row" -> {
                        marker="%from library_book%for update%";
                        exec(blocker,"select id from library_book where school_id=? and id=? for update",f.school(),BOOK);
                    }
                    case "archiveLoan" -> {
                        marker="%from library_loan%returned_at%";
                        exec(blocker,"lock table library_loan in access exclusive mode");
                    }
                    case "readback" -> {
                        marker="%from library_book b%";
                        exec(blocker,"lock table library_copy in access exclusive mode");
                    }
                    default -> {
                        marker="%insert into audit_event%";
                        exec(blocker,"lock table audit_event in access exclusive mode");
                    }
                }
                var pending=pool.submit(()->save(f,MANAGER,gate.equals("archiveLoan")?OTHER:BOOK,0,
                    gate.equals("archiveLoan")?"ARCHIVED":"PUBLISHED").andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "auditMember"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "auditModule"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='library'",f.school());
                            case "auditSchool"->exec(c,"update school set active=false where id=?",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic title","9780306406157");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }
    private ResultActions list(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.path()).queryParam("limit","100").with(auth(actor)));
    }
    private ResultActions read(Fixture f,String actor,UUID book)throws Exception{
        return mvc.perform(get(f.path()+"/"+book).with(auth(actor)));
    }
    private ResultActions save(Fixture f,String actor,UUID book,long revision,String state)throws Exception{
        return mvc.perform(put(f.path()+"/"+book+"/state").with(auth(actor)).contentType("application/json")
            .content(json.writeValueAsString(Map.of("expectedRevision",revision,"state",state))));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void revoke(Connection c,Fixture f)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='library.manage'",f.school(),f.managerRole());
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),managerRole=UUID.randomUUID(),readerRole=UUID.randomUUID(),circRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic titles','#164E63','UTC','en-IN',false)",school,"synth-title-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,CIRC);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic circulation')",school,managerRole,school,readerRole,school,circRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'library.manage'),(?,?,'library.read'),(?,?,'library.loans.manage')",school,managerRole,school,readerRole,school,circRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,managerRole,school,READER,readerRole,school,CIRC,circRole);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-TITLE','Synthetic learner')",school,LEARNER);
            exec(c,"insert into library_book(school_id,id,title,author,isbn,state) values (?,?,'Synthetic title','Synthetic author','9780306406157','DRAFT'),(?,?,'Synthetic other title',null,null,'PUBLISHED')",school,BOOK,school,OTHER);
            exec(c,"insert into library_copy(school_id,book_id,id,accession_code) values (?,?,?,'TITLE-ONE'),(?,?,?,'TITLE-TWO')",school,BOOK,COPY,school,OTHER,OTHER_COPY);
            exec(c,"insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on) values (?,?,?,?,?,?,current_date-1,current_date+1)",school,LOAN,OTHER,OTHER_COPY,LEARNER,LOAN);
            c.commit();return new Fixture(school,managerRole,readerRole,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("library_book","library_copy","library_loan","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected title wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a76b0000-0000-4000-8000-%012d".formatted(n));}
}
