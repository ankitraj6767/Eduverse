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
import org.springframework.http.MediaType;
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
@Import(SchoolHomepageReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolHomepageReadAuthorityTest {
    static final String DRAFT="website.homepage.draft", PUBLISH="website.homepage.publish",
        AUTHOR="synthetic-homepage-late-author", REVIEWER="synthetic-homepage-late-reviewer", READER="synthetic-homepage-late-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic homepage identities");};}}
    record Fixture(UUID school,UUID role){
        String path(){return "/api/v1/schools/"+school+"/website/homepage";}
    }

    @Test void actualPointerWaitDeniesLostRoleOrMembershipIncludingAbsentPointer()throws Exception{
        for(var mode:List.of("grants","membership","absent","inactive")){
            var f=fixture();
            if(!mode.equals("absent"))populate(f);
            var before=stored(f);
            var reply=heldRead(f,copy->{
                switch(mode){
                    case "grants","absent" -> exec(copy,"delete from role_permission where school_id=? and role_id=?",f.school(),f.role());
                    case "membership" -> exec(copy,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                    case "inactive" -> exec(copy,"update school set active=false where id=?",f.school());
                    default -> throw new AssertionError(mode);
                }
            });
            assertThat(reply.getStatus()).isEqualTo(403);
            assertThat(reply.getHeader("Cache-Control")).contains("no-store");
            assertThat(reply.getContentAsString()).doesNotContain("Synthetic older publication","Synthetic latest private draft",
                "canPublish","canDraft","canWithdraw","published",AUTHOR,REVIEWER);
            assertThat(stored(f)).isEqualTo(before);
            read(f.path()+"/capabilities",READER).andExpect(status().isForbidden());
        }
    }

    @Test void remainingGrantControlsFlagsAfterWaitAndPeerContentStaysPrivate()throws Exception{
        var f=fixture();var peer=fixture();
        populate(f);populate(peer);
        var before=stored(f);var peerBefore=stored(peer);
        var both=read(f.path(),READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canDraft").value(true)).andExpect(jsonPath("$.canPublish").value(true))
            .andExpect(jsonPath("$.canWithdraw").value(true)).andReturn().getResponse().getContentAsString();
        var reply=heldRead(f,copy->exec(copy,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),PUBLISH));
        assertThat(reply.getStatus()).isEqualTo(200);
        var actual=json.readTree(reply.getContentAsString());var expected=json.readTree(both);
        assertThat(actual.path("draft")).isEqualTo(expected.path("draft"));
        assertThat(actual.path("published")).isEqualTo(expected.path("published"));
        assertThat(actual.path("canDraft").booleanValue()).isTrue();
        assertThat(actual.path("canPublish").booleanValue()).isFalse();
        assertThat(actual.path("canWithdraw").booleanValue()).isFalse();
        read(f.path()+"/capabilities",READER).andExpect(status().isOk());
        read(peer.path(),READER).andExpect(status().isOk()).andExpect(jsonPath("$.canPublish").value(true));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        read(f.path(),"synthetic-homepage-no-membership").andExpect(status().isForbidden());
    }

    @FunctionalInterface interface Change {void run(Connection c)throws Exception;}
    private org.springframework.mock.web.MockHttpServletResponse heldRead(Fixture f,Change change)throws Exception{
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table school_homepage_pointer in access exclusive mode");
            var task=pool.submit(()->read(f.path(),READER).andReturn().getResponse());
            try{
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query like '%school_homepage_pointer%'",pid)==0){
                    if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected PG pointer wait");
                    Thread.sleep(50);
                    exec(observer,"select pg_stat_clear_snapshot()");
                }
                try(var owner=db()){change.run(owner);}
            }finally{blocker.rollback();}
            return task.get(30,TimeUnit.SECONDS);
        }
    }
    private ResultActions read(String path,String actor)throws Exception{return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));}
    private void populate(Fixture f)throws Exception{
        var result=mvc.perform(put(f.path()+"/draft").with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0,\"blocks\":[{\"kind\":\"ABOUT\",\"heading\":\"Synthetic older publication\",\"body\":\"Synthetic text\"}]}"))
            .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        String id=json.readTree(result).path("snapshotId").asText();
        mvc.perform(put(f.path()+"/publish").with(jwt().jwt(j->j.subject(REVIEWER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":1,\"snapshotId\":\""+id+"\"}")).andExpect(status().isOk());
        mvc.perform(put(f.path()+"/draft").with(jwt().jwt(j->j.subject(AUTHOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":2,\"blocks\":[{\"kind\":\"ABOUT\",\"heading\":\"Synthetic latest private draft\",\"body\":\"Synthetic text\"}]}"))
            .andExpect(status().isOk());
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homepage authority','#164E63','UTC','en-IN',true)",school,"synth-homepage-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'website',true,1)",school);
            grant(c,school,READER,role,List.of(DRAFT,PUBLISH));
            grant(c,school,AUTHOR,UUID.randomUUID(),List.of(DRAFT));
            grant(c,school,REVIEWER,UUID.randomUUID(),List.of(PUBLISH));
            c.commit();
        }
        return new Fixture(school,role);
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,List<String> permissions)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("school_homepage_snapshot","school_homepage_pointer","audit_event")){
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
}
