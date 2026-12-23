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
@Import(ReviewedSchoolAccentTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedSchoolAccentTest {
    private static final String ACTOR="synthetic-accent-editor",PEER="synthetic-accent-peer",NO_GRANT="synthetic-accent-no-grant";
    private static final String OLD="#245Ea8",NEW="#2B674A";
    // Deliberately noncanonical stored values demonstrate that the accent
    // route does not invoke the legacy whole-brand normalization path.
    private static final String NAME=" Synthetic accent school ",LOCALE="en-in",ZONE="Asia/Kolkata";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic request identities");};}}

    record Fixture(UUID school,UUID role,String slug,String actor,boolean published){
        String path(){return "/api/v1/schools/"+school+"/branding/accent";}
        String legacy(){return "/api/v1/schools/"+school+"/branding";}
    }
    record Snapshot(String unrelated,String color,long revision,long auditCount){}

    @Test void onlyAccentChangesAndCurrentPublicationAndLegacyFieldsRemainExact()throws Exception{
        for(boolean published:List.of(true,false)){
            var f=fixture(ACTOR,true,published);var peer=fixture(PEER,true,true);var before=snapshot(f);var peerBefore=snapshot(peer);
            review(f,ACTOR).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.slug").value(f.slug()))
                .andExpect(jsonPath("$.brandColor").value(OLD)).andExpect(jsonPath("$.brandRevision").value(0))
                .andExpect(jsonPath("$.displayName").value(NAME)).andExpect(jsonPath("$.locale").value(LOCALE))
                .andExpect(jsonPath("$.publicEnabled").value(published)).andExpect(jsonPath("$.timezone").value(ZONE));
            review(peer,ACTOR).andExpect(status().isForbidden());
            change(peer,ACTOR,body(peer,0,OLD,NEW)).andExpect(status().isForbidden());
            change(f,ACTOR,body(f,0,OLD,NEW)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.brandColor").value(NEW))
                .andExpect(jsonPath("$.brandRevision").value(1)).andExpect(jsonPath("$.displayName").value(NAME))
                .andExpect(jsonPath("$.locale").value(LOCALE)).andExpect(jsonPath("$.publicEnabled").value(published))
                .andExpect(jsonPath("$.timezone").value(ZONE)).andExpect(jsonPath("$.slug").value(f.slug()));
            review(f,ACTOR).andExpect(status().isOk()).andExpect(jsonPath("$.brandRevision").value(1))
                .andExpect(jsonPath("$.brandColor").value(NEW));
            mvc.perform(get(f.legacy()).with(jwt().jwt(j->j.subject(ACTOR))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.brandColor").value(NEW)).andExpect(jsonPath("$.locale").value(LOCALE));
            var publicPage=mvc.perform(get("/api/v1/public/schools/"+f.slug()));
            if(published)publicPage.andExpect(status().isOk()).andExpect(jsonPath("$.brandColor").value(NEW));
            else publicPage.andExpect(status().isNotFound());
            change(f,ACTOR,body(f,0,OLD,NEW)).andExpect(status().isConflict());
            var after=snapshot(f);
            assertThat(after.unrelated()).isEqualTo(before.unrelated());
            assertThat(after.color()).isEqualTo(NEW);assertThat(after.revision()).isEqualTo(1);
            assertThat(after.auditCount()).isEqualTo(before.auditCount()+1);
            assertThat(snapshot(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='school.branding.updated' and resource_id=?",f.school(),ACTOR,f.school())).isEqualTo(1);
            }
        }
    }

    @Test void staleDifferentReviewAndMalformedExtraFieldsNeverChangeSchoolOrAudit()throws Exception{
        var f=fixture(ACTOR,true,false);var denied=fixture(NO_GRANT,false,true);var before=snapshot(f);var deniedBefore=snapshot(denied);
        review(denied,NO_GRANT).andExpect(status().isForbidden());change(denied,NO_GRANT,body(denied,0,OLD,NEW)).andExpect(status().isForbidden());
        mvc.perform(get(f.path())).andExpect(status().isUnauthorized());
        mvc.perform(get(f.path()).queryParam("other","1").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isBadRequest());
        mvc.perform(put(f.path()).queryParam("other","1").with(jwt().jwt(j->j.subject(ACTOR)))
            .contentType(MediaType.APPLICATION_JSON).content(body(f,0,OLD,NEW))).andExpect(status().isBadRequest());
        change(f,ACTOR,body(f,1,OLD,NEW)).andExpect(status().isConflict());
        change(f,ACTOR,body(f,0,"#111111",NEW)).andExpect(status().isConflict());
        change(f,ACTOR,body(f,0,OLD,NEW).replace(f.slug(),"wrong-school")).andExpect(status().isConflict());
        change(f,ACTOR,body(f,0,OLD,NEW).replace("\"expectedPublicEnabled\":false","\"expectedPublicEnabled\":true"))
            .andExpect(status().isConflict());
        String valid=body(f,0,OLD,NEW);
        for(String bad:List.of(valid.substring(0,valid.length()-1)+",\"locale\":\"fr-FR\"}",
            valid.substring(0,valid.length()-1)+",\"publicEnabled\":true}",
            valid.substring(0,valid.length()-1)+",\"brandColor\":\"#111111\"}",
            valid+"{}",valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":9007199254740991"),
            valid.replace(NEW,"#123"),body(f,0,OLD,OLD.toUpperCase())," ".repeat(2049)+valid)){
            change(f,ACTOR,bad).andExpect(status().isBadRequest());
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(denied)).isEqualTo(deniedBefore);
    }

    @Test void realRowAndAuditWaitGrantLossRollsBackExactAccentAndAudit()throws Exception{
        for(boolean auditWait:List.of(false,true)){
            var f=fixture(ACTOR,true,true);var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                if(auditWait)exec(blocker,"lock table audit_event in access exclusive mode");
                else exec(blocker,"select id from school where id=? for update",f.school());
                var pending=pool.submit(()->change(f,ACTOR,body(f,0,OLD,NEW)).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(12);
                    String waiting=auditWait?"""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='audit_event'::regclass and l.mode='RowExclusiveLock'
                          and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock' and ?=any(pg_blocking_pids(a.pid))
                        """:"""
                        select count(*) from pg_stat_activity a where a.usename='edu_app' and a.wait_event_type='Lock'
                          and a.query ilike '%from school%for update%' and ?=any(pg_blocking_pids(a.pid))
                        """;
                    while(count(blocker,waiting,pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact accent row/audit wait");
                        Thread.sleep(20);exec(blocker,"select pg_stat_clear_snapshot()");
                    }
                    try(var owner=db()){
                        exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='schools.brand.configure'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);
                assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).doesNotContain("brandColor","brandRevision",NEW,NAME);
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions review(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions change(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(put(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    private String body(Fixture f,long rev,String old,String next)throws Exception{
        return json.writeValueAsString(Map.of("expectedSlug",f.slug(),"expectedRevision",rev,"expectedColor",old,
            "expectedPublicEnabled",f.published(),"brandColor",next));
    }
    private static Fixture fixture(String actor,boolean grant,boolean published)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();String slug="synthetic-accent-"+school;
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,?,?,?,?,?)",school,slug,NAME,OLD,ZONE,LOCALE,published);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic accent manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            if(grant)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.brand.configure')",school,role);
            c.commit();
        }
        return new Fixture(school,role,slug,actor,published);
    }
    private static Snapshot snapshot(Fixture f)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            select (to_jsonb(s)-'brand_color'-'brand_revision')::text,brand_color,brand_revision
            from school s where id=?
            """)){
            q.setObject(1,f.school());
            try(var r=q.executeQuery()){
                assertThat(r.next()).isTrue();
                return new Snapshot(r.getString(1),r.getString(2),r.getLong(3),
                    count(c,"select count(*) from audit_event where school_id=?",f.school()));
            }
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
