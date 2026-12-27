package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(MemberLibraryLoanPageCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class MemberLibraryLoanPageCurrentAuthorityTest {
    private static final UUID CHILD=id(1),EMPTY=id(2),OTHER=id(3),OPEN=id(11),RETURNED=id(12),FOREIGN=id(13),END=id(99);
    private static final String MEMBER="synthetic-library-page-learner",GUARDIAN="synthetic-library-page-guardian",
        EMPTY_MEMBER="synthetic-library-page-empty",PEER_MEMBER="synthetic-library-page-peer-learner",
        PEER_GUARDIAN="synthetic-library-page-peer-guardian";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,String member,String guardian){
        String mine(){return "/api/v1/schools/"+school+"/my-library/loans";}
        String child(UUID student){return mine()+"/children/"+student;}
    }

    @Test void ownAndLinkedChildPagesPreserveHistoricalReturnedLoanAndExactBoundedProjectionWithoutCurrentPlacement()throws Exception{
        var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
        var before=stored(f);var peerBefore=stored(peer);
        for(boolean child:List.of(false,true)){
            String path=child?f.child(CHILD):f.mine(),actor=child?GUARDIAN:MEMBER;
            read(path,actor,1,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].length()").value(6))
                .andExpect(jsonPath("$[0].cursor").value(OPEN.toString())).andExpect(jsonPath("$[0].title").value("Synthetic open title"))
                .andExpect(jsonPath("$[0].author").value("Synthetic author")).andExpect(jsonPath("$[0].issuedOn").value("2020-05-01"))
                .andExpect(jsonPath("$[0].dueOn").value("2020-05-10")).andExpect(jsonPath("$[0].returnedOn").value(org.hamcrest.Matchers.nullValue()));
            read(path,actor,1,OPEN).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].length()").value(6)).andExpect(jsonPath("$[0].cursor").value(RETURNED.toString()))
                .andExpect(jsonPath("$[0].title").value("Synthetic archived title"))
                .andExpect(jsonPath("$[0].returnedOn").value("2020-05-06"));
            read(path,actor,100,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
            read(path,actor,1,RETURNED).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            read(path,actor,101,null).andExpect(status().isBadRequest());
        }
        read(f.mine(),EMPTY_MEMBER,50,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        read(f.child(EMPTY),GUARDIAN,50,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        read(f.child(OTHER),GUARDIAN,50,null).andExpect(status().isNotFound());
        read(f.mine(),GUARDIAN,50,null).andExpect(status().isNotFound());
        read(f.child(CHILD),MEMBER,50,null).andExpect(status().isNotFound());
        read(peer.mine(),MEMBER,50,null).andExpect(status().isNotFound());
        read(peer.child(CHILD),GUARDIAN,50,null).andExpect(status().isNotFound());
        try(var c=db()){assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();}
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realLoanTableWaitReprovesMemberLinkAndModuleBeforeNonemptyOrEmptyPage()throws Exception{
        for(boolean child:List.of(false,true))for(boolean empty:List.of(false,true))for(String loss:List.of("member","link","module")){
            var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
            var before=stored(f);var peerBefore=stored(peer);
            String path=child?f.child(CHILD):f.mine(),actor=child?GUARDIAN:MEMBER;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table library_loan in access exclusive mode");
                var pending=pool.submit(()->read(path,actor,50,empty?END:null).andReturn().getResponse());
                try{await(observer,pid,"%from library_loan%",pending);lose(blocker,f,child,loss);blocker.commit();}
                finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                int expected=loss.equals("module")?403:404;
                assertThat(response.getStatus()).as("child="+child+" empty="+empty+" "+loss).isEqualTo(expected);
                assertThat(json.readTree(response.getContentAsString())).isEqualTo(json.createObjectNode()
                    .put("type","about:blank").put("title",expected==403?"Forbidden":"Not Found").put("status",expected).put("instance",path));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void initialRelationshipTableWaitReobservesDisabledModuleBeforeAbsentChild()throws Exception{
        var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
        var before=stored(f);var peerBefore=stored(peer);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table guardian_relationship in access exclusive mode");
            var pending=pool.submit(()->read(f.child(OTHER),GUARDIAN,50,null).andReturn().getResponse().getStatus());
            try{await(observer,pid,"%guardian_relationship%",pending);lose(blocker,f,true,"module");blocker.commit();}
            finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
        read(f.mine(),MEMBER,50,null).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void freshPageAfterRealBookTableWaitIncludesCurrentReturnWithoutWritingHistory()throws Exception{
        for(boolean child:List.of(false,true)){
            var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
            var protectedBefore=protectedRows(f);var peerBefore=stored(peer);
            String path=child?f.child(CHILD):f.mine(),actor=child?GUARDIAN:MEMBER;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table library_book in access exclusive mode");
                var pending=pool.submit(()->read(path,actor,50,null).andReturn().getResponse());
                try{await(observer,pid,"%join library_book%",pending);
                    exec(blocker,"update library_loan set returned_on=date '2020-05-07',returned_at=timestamptz '2020-05-07 00:00:00+00' where school_id=? and id=?",f.school(),OPEN);
                    blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(200);assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
                var rows=json.readTree(response.getContentAsString());
                assertThat(rows.size()).isEqualTo(2);assertThat(rows.get(0).size()).isEqualTo(6);
                assertThat(rows.get(0).path("cursor").asText()).isEqualTo(OPEN.toString());
                assertThat(rows.get(0).path("returnedOn").asText()).isEqualTo("2020-05-07");
                assertThat(rows.get(1).path("returnedOn").asText()).isEqualTo("2020-05-06");
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from library_loan where school_id=?",f.school())).isEqualTo(3);
                assertThat(count(c,"select count(*) from library_loan where school_id=? and id=? and returned_on=date '2020-05-07'",f.school(),OPEN)).isOne();
                assertThat(count(c,"select count(*) from library_loan where school_id=? and id=? and returned_on is null",f.school(),FOREIGN)).isOne();
            }
            assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void linkedChildPointReturnsExactHistoricalLoanWithOriginalPrivateProjection()throws Exception{
        var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
        var before=stored(f);var peerBefore=stored(peer);
        var open=point(f.child(CHILD)+"/"+OPEN,GUARDIAN)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse();
        var rows=json.readTree(open.getContentAsString());
        assertThat(rows.isObject()).isTrue();
        assertThat(rows.size()).isEqualTo(6);
        assertThat(rows.path("cursor").asText()).isEqualTo(OPEN.toString());
        assertThat(rows.path("title").asText()).isEqualTo("Synthetic open title");
        assertThat(rows.path("author").asText()).isEqualTo("Synthetic author");
        assertThat(rows.path("issuedOn").asText()).isEqualTo("2020-05-01");
        assertThat(rows.path("dueOn").asText()).isEqualTo("2020-05-10");
        assertThat(rows.path("returnedOn").isNull()).isTrue();
        var returned=point(f.child(CHILD)+"/"+RETURNED,GUARDIAN)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse();
        var history=json.readTree(returned.getContentAsString());
        assertThat(history.size()).isEqualTo(6);
        assertThat(history.path("cursor").asText()).isEqualTo(RETURNED.toString());
        assertThat(history.path("title").asText()).isEqualTo("Synthetic archived title");
        assertThat(history.path("returnedOn").asText()).isEqualTo("2020-05-06");
        read(f.child(CHILD),GUARDIAN,100,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2));
        try(var c=db()){assertThat(count(c,"select count(*) from student_placement where school_id=?",f.school())).isZero();}
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void linkedChildPointDoesNotSubstituteAnotherRecordOrChangeExistingScope()throws Exception{
        var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
        var before=stored(f);var peerBefore=stored(peer);
        // A missing exact cursor between existing rows does not yield the
        // next record; the linked empty child's own history also stays empty.
        point(f.child(CHILD)+"/"+id(10),GUARDIAN).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        point(f.child(CHILD)+"/"+FOREIGN,GUARDIAN).andExpect(status().isNotFound());
        point(f.child(EMPTY)+"/"+OPEN,GUARDIAN).andExpect(status().isNotFound());
        point(f.child(OTHER)+"/"+FOREIGN,GUARDIAN).andExpect(status().isNotFound());
        point(f.child(CHILD)+"/"+OPEN,MEMBER).andExpect(status().isNotFound());
        point(peer.child(CHILD)+"/"+OPEN,GUARDIAN).andExpect(status().isNotFound());
        point(f.mine()+"/"+OPEN,MEMBER).andExpect(status().isOk()).andExpect(jsonPath("$.cursor").value(OPEN.toString()));
        try(var c=db()){lose(c,f,true,"link");}
        point(f.child(CHILD)+"/"+OPEN,GUARDIAN).andExpect(status().isNotFound());
        try(var c=db()){lose(c,f,true,"module");}
        point(f.child(EMPTY)+"/"+OPEN,GUARDIAN).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void linkedChildPointObservesRecordedReturnAfterBookRelationWait()throws Exception{
        var f=fixture(MEMBER,GUARDIAN);var peer=fixture(PEER_MEMBER,PEER_GUARDIAN);
        var protectedBefore=protectedRows(f);var peerBefore=stored(peer);
        String path=f.child(CHILD)+"/"+OPEN;
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table library_book in access exclusive mode");
            var pending=pool.submit(()->point(path,GUARDIAN).andReturn().getResponse());
            try{await(observer,pid,"%join library_book%",pending);
                exec(blocker,"update library_loan set returned_on=date '2020-05-07',returned_at=timestamptz '2020-05-07 00:00:00+00' where school_id=? and id=?",f.school(),OPEN);
                blocker.commit();
            }finally{blocker.rollback();}
            var response=pending.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(200);
            assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
            var row=json.readTree(response.getContentAsString());
            assertThat(row.size()).isEqualTo(6);
            assertThat(row.path("cursor").asText()).isEqualTo(OPEN.toString());
            assertThat(row.path("returnedOn").asText()).isEqualTo("2020-05-07");
        }
        try(var c=db()){
            assertThat(count(c,"select count(*) from library_loan where school_id=?",f.school())).isEqualTo(3);
            assertThat(count(c,"select count(*) from library_loan where school_id=? and id=? and returned_on=date '2020-05-07'",f.school(),OPEN)).isOne();
        }
        assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    private ResultActions point(String path,String actor)throws Exception{
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions read(String path,String actor,int limit,UUID after)throws Exception{
        var request=get(path).with(jwt().jwt(j->j.subject(actor))).queryParam("limit",String.valueOf(limit));
        if(after!=null)request.queryParam("after",after.toString());
        return mvc.perform(request);
    }
    private static void lose(Connection c,Fixture f,boolean child,String loss)throws Exception{
        String actor=child?f.guardian():f.member();
        switch(loss){
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
            case "link"->exec(c,"update "+(child?"guardian_relationship":"student_account")+" set revoked_at=clock_timestamp() where school_id=? and student_id=? and subject=?",f.school(),CHILD,actor);
            case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='library'",f.school());
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String member,String guardian)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic private library','#164E63','UTC','en-IN',false)",school,"synth-member-library-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'library',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,member,school,guardian,school,EMPTY_MEMBER);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'LOAN-1','Synthetic learner'),(?,?,'LOAN-2','Synthetic empty learner'),(?,?,'LOAN-3','Synthetic unrelated learner')",school,CHILD,school,EMPTY,school,OTHER);
            exec(c,"insert into student_account(school_id,student_id,subject,linked_at) values (?,?,?,timestamptz '2021-01-01 00:00:00+00'),(?,?,?,timestamptz '2021-01-01 00:00:00+00')",school,CHILD,member,school,EMPTY,EMPTY_MEMBER);
            exec(c,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,timestamptz '2021-01-01 00:00:00+00'),(?,?,?,timestamptz '2021-01-01 00:00:00+00')",school,CHILD,guardian,school,EMPTY,guardian);
            seedLoan(c,school,CHILD,OPEN,"Synthetic open title",false);
            seedLoan(c,school,CHILD,RETURNED,"Synthetic archived title",true);
            seedLoan(c,school,OTHER,FOREIGN,"Synthetic unrelated title",false);
            c.commit();return new Fixture(school,member,guardian);
        }
    }
    private static void seedLoan(Connection c,UUID school,UUID student,UUID loan,String title,boolean returned)throws Exception{
        UUID book=UUID.randomUUID(),copy=UUID.randomUUID();
        exec(c,"insert into library_book(school_id,id,title,author,state) values (?,?,?,'Synthetic author',?)",school,book,title,returned?"ARCHIVED":"PUBLISHED");
        exec(c,"insert into library_copy(school_id,book_id,id,accession_code,status) values (?,?,?,?,?)",school,book,copy,"SYN-"+loan.toString().substring(24),returned?"RETIRED":"ACTIVE");
        exec(c,"""
            insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on,issued_at,returned_on,returned_at)
            values (?,?,?,?,?,?,date '2020-05-01',date '2020-05-10',timestamptz '2020-05-01 00:00:00+00',
                case when ? then date '2020-05-06' else null end,case when ? then timestamptz '2020-05-06 00:00:00+00' else null end)
            """,school,loan,book,copy,student,UUID.randomUUID(),returned,returned);
    }
    private static List<String> stored(Fixture f)throws Exception{return digest(f,List.of("library_book","library_copy","library_loan","student","student_placement","audit_event"));}
    private static List<String> protectedRows(Fixture f)throws Exception{return digest(f,List.of("library_book","library_copy","student","student_placement","audit_event"));}
    private static List<String> digest(Fixture f,List<String> tables)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:tables){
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected library page wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a2770000-0000-4000-8000-%012d".formatted(n));}
}
