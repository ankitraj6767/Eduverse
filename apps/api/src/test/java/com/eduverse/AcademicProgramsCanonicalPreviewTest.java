package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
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
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(AcademicProgramsCanonicalPreviewTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AcademicProgramsCanonicalPreviewTest {
    private static final String AUTHOR="synthetic-programs-preview-author", PEER="synthetic-programs-preview-peer",
        MEMBER="synthetic-programs-preview-member", GRANT="website.pages.draft";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String draft(){return "/api/v1/schools/"+school+"/website/pages/academic-programs/draft";}
        String preview(){return draft()+"/preview";}
    }

    @Test void canonicalMultilingualProposalIsReadOnlyAndExplicitExistingAppendMatchesReview()throws Exception{
        var f=fixture(AUTHOR,true);var peer=fixture(PEER,true);
        var before=stored(f);var peerBefore=stored(peer);
        var raw=body("\u2003Cafe\u0301 学習\u3000","  概要 ","  पाठ्यक्रम  "," Cafe\u0301 "," Re\u0301sume\u0301 ","  学習 ");
        var canonical=body("Café 学習","概要","पाठ्यक्रम","Café","Résumé","学習");
        var proposal=preview(f,AUTHOR,input(0,raw)).andReturn().getResponse();
        assertThat(proposal.getStatus()).isEqualTo(200);
        assertThat(proposal.getHeader("Cache-Control")).isEqualTo("no-store");
        var observed=json.readTree(proposal.getContentAsByteArray());
        assertThat(observed).isEqualTo(json.createObjectNode().put("expectedRevision",0).set("proposal",canonical));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        // Preview cannot save; only this explicit existing append does.
        var receipt=save(f,AUTHOR,input(0,(ObjectNode)observed.path("proposal"))).andReturn().getResponse();
        assertThat(receipt.getStatus()).isEqualTo(200);
        assertThat(json.readTree(receipt.getContentAsByteArray())).isEqualTo(json.createObjectNode().put("revision",1));
        var saved=mvc.perform(get(f.draft()).with(jwt().jwt(j->j.subject(AUTHOR)))).andReturn().getResponse();
        assertThat(saved.getStatus()).isEqualTo(200);
        assertThat(json.readTree(saved.getContentAsByteArray())).isEqualTo(json.createObjectNode().put("revision",1).set("draft",canonical));
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_academic_programs_draft where school_id=? and revision=1 and document=cast(? as jsonb)",f.school(),canonical.toString())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='website.academic-programs.drafted' and actor_subject=?",f.school(),AUTHOR)).isOne();
            assertThat(count(c,"select count(*) from school_academic_programs_publication where school_id=?",f.school())).isZero();
        }
        var after=stored(f);
        var next=body("Proposed replacement","Overview","Learning content","Programme","Description","Programmes");
        var nextResult=preview(f,AUTHOR,input(1,next)).andReturn().getResponse();
        assertThat(nextResult.getStatus()).isEqualTo(200);
        assertThat(json.readTree(nextResult.getContentAsByteArray())).isEqualTo(json.createObjectNode().put("expectedRevision",1).set("proposal",next));
        denied(preview(f,AUTHOR,input(0,next)).andReturn().getResponse(),409,f);
        assertThat(stored(f)).isEqualTo(after);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void identicalStrictNativeParserRejectsMalformedLinksAndNormalizedDuplicatesWithoutWrites()throws Exception{
        var f=fixture(AUTHOR,true);var peer=fixture(PEER,true);
        var before=stored(f);var peerBefore=stored(peer);
        var good=body("Programmes","Overview","Learning","Course","Description","Programmes");
        var valid=input(0,good);
        var duplicate=body("Programmes","Overview","Learning","Cafe\u0301","Description","Programmes");
        ((ObjectNode)duplicate.path("blocks").get(1)).withArray("items").addObject().put("title","Café").put("summary","Another description");
        for(String malformed:List.of(input(0,duplicate),input(0,body("https://example.invalid","Overview","Learning","Course","Description","Programmes")),
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"expectedRevision\":0"),
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),valid.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"unknown\":true"),
            valid+"{}",valid.replace("\"Description\"","null"),valid.replace("\"Description\"","\"<markup>\""))){
            var review=preview(f,AUTHOR,malformed).andReturn().getResponse();
            var append=save(f,AUTHOR,malformed).andReturn().getResponse();
            assertThat(review.getStatus()).isEqualTo(400);assertThat(append.getStatus()).isEqualTo(400);
        }
        var oversized=valid+" ".repeat(25*1024);
        assertThat(preview(f,AUTHOR,oversized).andReturn().getResponse().getStatus()).isEqualTo(413);
        assertThat(mvc.perform(post(f.preview()).with(jwt().jwt(j->j.subject(AUTHOR)))
            .contentType(MediaType.TEXT_PLAIN).content(valid)).andReturn().getResponse().getStatus()).isEqualTo(415);
        assertThat(mvc.perform(post(f.preview()).queryParam("unexpected","1").with(jwt().jwt(j->j.subject(AUTHOR)))
            .contentType(MediaType.APPLICATION_JSON).content(valid)).andReturn().getResponse().getStatus()).isEqualTo(400);
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactCurrentAuthorityAndRevisionDenyForeignDefaultOffInactiveAndStale()throws Exception{
        var f=fixture(AUTHOR,true);var peer=fixture(PEER,true);var off=fixture(AUTHOR,false);var inactive=fixture(AUTHOR,true);
        try(var c=db()){execute(c,"update school set active=false where id=?",inactive.school());}
        var before=stored(f);var peerBefore=stored(peer);var offBefore=stored(off);var inactiveBefore=stored(inactive);
        var input=input(99,body("Programmes","Overview","Learning","Course","Description","Programmes"));
        denied(preview(f,AUTHOR,input).andReturn().getResponse(),409,f);
        denied(preview(f,MEMBER,input).andReturn().getResponse(),403,f);
        denied(preview(peer,AUTHOR,input).andReturn().getResponse(),403,peer);
        denied(preview(off,AUTHOR,input).andReturn().getResponse(),403,off);
        denied(preview(inactive,AUTHOR,input).andReturn().getResponse(),403,inactive);
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        assertThat(stored(off)).isEqualTo(offBefore);assertThat(stored(inactive)).isEqualTo(inactiveBefore);
    }

    @Test void actualDraftRelationWaitReprovesAuthorityBeforeCurrentOrStaleRevision()throws Exception{
        for(String loss:List.of("grant","member","module","school"))for(long expected:List.of(0L,99L)){
            var f=fixture(AUTHOR,true);var peer=fixture(PEER,true);
            var before=stored(f);var peerBefore=stored(peer);
            var result=afterWait(f,input(expected,body("Programmes","Overview","Learning","Course","Description","Programmes")),c->{
                switch(loss){
                    case "grant"->execute(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),GRANT);
                    case "member"->execute(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),AUTHOR);
                    case "module"->execute(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='website'",f.school());
                    case "school"->execute(c,"update school set active=false where id=?",f.school());
                    default->throw new AssertionError(loss);
                }
            });
            denied(result,403,f);
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualDraftRelationWaitReobservesRevisionWithoutReturningStoredContent()throws Exception{
        var f=fixture(AUTHOR,true);var peer=fixture(PEER,true);var peerBefore=stored(peer);
        var caller=body("Caller proposal","Overview","Learning","Course","Description","Programmes");
        var committed=body("Owner synthetic stored proposal","Overview","Different content","Course","Description","Programmes");
        var result=afterWait(f,input(0,caller),c->execute(c,
            "insert into school_academic_programs_draft(school_id,revision,id,author_subject,document) values (?,1,?,?,cast(? as jsonb))",
            f.school(),UUID.randomUUID(),AUTHOR,committed.toString()));
        denied(result,409,f);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_academic_programs_draft where school_id=? and revision=1 and document=cast(? as jsonb)",f.school(),committed.toString())).isOne();
            assertThat(count(c,"select count(*) from school_academic_programs_draft where school_id=?",f.school())).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from school_academic_programs_publication where school_id=?",f.school())).isZero();
        }
        var before=stored(f);
        var fresh=preview(f,AUTHOR,input(1,caller)).andReturn().getResponse();
        assertThat(fresh.getStatus()).isEqualTo(200);
        assertThat(json.readTree(fresh.getContentAsByteArray())).isEqualTo(json.createObjectNode().put("expectedRevision",1).set("proposal",caller));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @FunctionalInterface interface SyntheticChange{void apply(Connection blocker)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse afterWait(Fixture f,String input,SyntheticChange change)throws Exception{
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            execute(blocker,"lock table school_academic_programs_draft in access exclusive mode");
            var pending=pool.submit(()->preview(f,AUTHOR,input).andReturn().getResponse());
            try{
                await(observer,pid,"%with authorized as materialized%",pending);
                change.apply(blocker);blocker.commit();
            }finally{blocker.rollback();}
            return pending.get(30,TimeUnit.SECONDS);
        }
    }
    private ResultActions preview(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(post(f.preview()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    private ResultActions save(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(put(f.draft()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    private void denied(org.springframework.mock.web.MockHttpServletResponse response,int status,Fixture f)throws Exception{
        assertThat(response.getStatus()).isEqualTo(status);
        assertThat(json.readTree(response.getContentAsByteArray())).isEqualTo(json.createObjectNode()
            .put("type","about:blank").put("title",HttpStatus.valueOf(status).getReasonPhrase()).put("status",status).put("instance",f.preview()));
    }
    private ObjectNode body(String title,String overview,String text,String label,String summary,String heading){
        var doc=json.createObjectNode().put("title",title);var blocks=doc.putArray("blocks");
        blocks.addObject().put("kind","OVERVIEW").put("heading",overview).put("body",text);
        blocks.addObject().put("kind","PROGRAMS").put("heading",heading).putArray("items").addObject().put("title",label).put("summary",summary);
        return doc;
    }
    private String input(long revision,ObjectNode doc){return doc.deepCopy().put("expectedRevision",revision).toString();}
    private static Fixture fixture(String actor,boolean enabled)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic private programs','#164E63','UTC','en-IN',false)",school,"synth-program-preview-"+school);
            if(enabled)execute(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'website',true,1)",school);
            for(String subject:List.of(actor,MEMBER))execute(c,"insert into school_membership(school_id,subject,active) values (?,?,true)",school,subject);
            execute(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic draft author')",school,role);
            execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,GRANT);
            execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:List.of("school_academic_programs_draft","school_academic_programs_publication","audit_event")){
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected canonical programs preview wait");
            Thread.sleep(50);execute(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var result=p.executeQuery()){result.next();return result.getLong(1);}}
    }
}
