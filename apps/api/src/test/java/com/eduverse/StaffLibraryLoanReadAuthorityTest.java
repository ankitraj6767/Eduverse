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
@Import(StaffLibraryLoanReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffLibraryLoanReadAuthorityTest {
    private static final UUID BOOK=id(1),OTHER=id(2),COPY=id(3),OTHER_COPY=id(4),LOAN=id(5),LEARNER=id(6),UNKNOWN=id(7);
    private static final String MANAGER="synthetic-loan-read-manager",PEER="synthetic-loan-read-peer",READER="synthetic-loan-read-reader",CIRC="synthetic-loan-read-circulation";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic title identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID readerRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/library/loans";}
    }

    @Test void originalStaffListAndExactKeepReadOrManagePagingDtoAndPeerIsolation()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        mvc.perform(get(f.path())).andExpect(status().isUnauthorized());
        for(String actor:List.of(MANAGER,READER)){
            list(f,actor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(LOAN.toString()));
            list(f,actor,LOAN).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(0));
            var point=read(f,actor,LOAN).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.id").value(LOAN.toString())).andExpect(jsonPath("$.bookId").value(OTHER.toString()))
                .andExpect(jsonPath("$.copyId").value(OTHER_COPY.toString())).andExpect(jsonPath("$.studentId").value(LEARNER.toString()))
                .andExpect(jsonPath("$.studentName").value("Synthetic learner")).andExpect(jsonPath("$.title").value("Synthetic other title"))
                .andExpect(jsonPath("$.accessionCode").value("TITLE-TWO")).andReturn().getResponse();
            var keys=new java.util.HashSet<String>();json.readTree(point.getContentAsString()).fieldNames().forEachRemaining(keys::add);
            assertThat(keys).containsExactlyInAnyOrder("id","bookId","copyId","studentId","title","accessionCode","studentName","issuedOn","dueOn","returnedOn");
            read(f,actor,UNKNOWN).andExpect(status().isNotFound());
        }
        read(peer,PEER,LOAN).andExpect(status().isOk());
        read(peer,MANAGER,LOAN).andExpect(status().isForbidden());
        list(peer,MANAGER,null).andExpect(status().isForbidden());
        list(f,CIRC,null).andExpect(status().isForbidden());
        read(f,CIRC,LOAN).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualRelationWaitDeniesLateAuthorityIncludingMissingAndEmptyReads()throws Exception{
        for(String gate:List.of("readerGrant","managerGrant","member","school","module","absent","empty")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String actor=gate.equals("readerGrant")||gate.equals("empty")?READER:MANAGER;
            boolean isList=gate.equals("readerGrant")||gate.equals("module")||gate.equals("empty");
            UUID point=gate.equals("absent")?UNKNOWN:LOAN;
            String path=isList?f.path():f.path()+"/"+point;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table library_loan in access exclusive mode");
                var pending=pool.submit(()->(isList?list(f,actor,gate.equals("empty")?LOAN:null):
                    read(f,actor,point)).andReturn().getResponse());
                try{
                    await(observer,pid,"%from library_loan l%",pending);
                    try(var c=db()){
                        switch(gate){
                            case "readerGrant","empty" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='library.loans.read'",f.school(),f.readerRole());
                            case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "school" -> exec(c,"update school set active=false where id=?",f.school());
                            case "module" -> exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='library'",f.school());
                            default -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='library.loans.manage'",f.school(),f.managerRole());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                String body=denied.getContentAsString();
                if(!body.isBlank()){
                    var node=json.readTree(body);
                    assertThat(node.isObject()).isTrue();
                    if(node.has("instance")){
                        assertThat(node.path("instance").asText()).isEqualTo(path);
                        ((com.fasterxml.jackson.databind.node.ObjectNode)node).remove("instance");
                    }
                    assertThat(node.toString()).doesNotContain("Synthetic learner","Synthetic other title","TITLE-TWO",
                        LEARNER.toString(),OTHER.toString(),OTHER_COPY.toString(),LOAN.toString(),"studentName","studentId","accessionCode");
                }
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void noAuthorityBeforeModuleWaitDeniesAndGrantNeedsNewRequest()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library");
            try{
                // Remove the existing grant before either request. Neither may
                // wait on the held key and inherit a future grant.
                exec(observer,"delete from role_permission where school_id=? and role_id=? and permission='library.loans.read'",f.school(),f.readerRole());
                var listDenied=pool.submit(()->list(f,READER,null).andReturn().getResponse());
                var deniedList=listDenied.get(10,TimeUnit.SECONDS);
                assertThat(deniedList.getStatus()).isEqualTo(403);
                assertThat(deniedList.getHeader("Cache-Control")).contains("no-store");
                assertThat(deniedList.getContentAsString()).doesNotContain("Synthetic learner","TITLE-TWO");
                var pointDenied=pool.submit(()->read(f,READER,LOAN).andReturn().getResponse());
                var deniedPoint=pointDenied.get(10,TimeUnit.SECONDS);
                assertThat(deniedPoint.getStatus()).isEqualTo(403);
                assertThat(deniedPoint.getHeader("Cache-Control")).contains("no-store");
                assertThat(deniedPoint.getContentAsString()).doesNotContain("Synthetic learner","TITLE-TWO");
                exec(observer,"insert into role_permission(school_id,role_id,permission) values (?,?,'library.loans.read')",f.school(),f.readerRole());
            }finally{blocker.rollback();}
        }
        list(f,READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        read(f,READER,LOAN).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(LOAN.toString()));
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void initiallyAuthorizedRequestLosesGrantWhileWaitingForModuleKey()throws Exception{
        for(boolean isList:List.of(true,false)){
            var f=fixture(MANAGER);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":library");
                String actor=isList?READER:MANAGER;
                var pending=pool.submit(()->(isList?list(f,actor,null):read(f,actor,LOAN)).andReturn().getResponse());
                try{
                    await(observer,pid,"%module_lock%",pending);
                    exec(observer,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),
                        isList?f.readerRole():f.managerRole(),isList?"library.loans.read":"library.loans.manage");
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic learner","Synthetic other title","TITLE-TWO");
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private ResultActions list(Fixture f,String actor,UUID after)throws Exception{
        var request=get(f.path()).queryParam("limit","1").with(auth(actor));
        if(after!=null)request.queryParam("after",after.toString());
        return mvc.perform(request);
    }
    private ResultActions read(Fixture f,String actor,UUID loan)throws Exception{
        return mvc.perform(get(f.path()+"/"+loan).with(auth(actor)));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),managerRole=UUID.randomUUID(),readerRole=UUID.randomUUID(),circRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic circulation read','#164E63','UTC','en-IN',false)",school,"synth-loan-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,CIRC);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader'),(?,?,'Synthetic circulation')",school,managerRole,school,readerRole,school,circRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'library.loans.manage'),(?,?,'library.loans.read'),(?,?,'library.manage')",school,managerRole,school,readerRole,school,circRole);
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
            for(String table:List.of("library_book","library_copy","library_loan","student","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected staff loan wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a96c0000-0000-4000-8000-%012d".formatted(n));}
}
