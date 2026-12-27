package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(GuardianChildPageCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class GuardianChildPageCurrentAuthorityTest {
    private static final String GUARDIAN="synthetic-current-page-guardian",PEER="synthetic-current-page-peer",
        UNLINKED="synthetic-current-page-unlinked";
    private static final UUID CHILD=id(1),SIBLING=id(2),OTHER=id(3);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture claims only");};}
    }

    @Test void exactPrivateCurrentPageUsesOriginalCursorAndNeverWidensToPeers()throws Exception{
        UUID school=seed(GUARDIAN),foreign=seed(PEER);
        String before=snapshot(school),foreignBefore=snapshot(foreign);
        assertPage(read(school,GUARDIAN,1,null),List.of(CHILD),List.of("Synthetic child"));
        assertPage(read(school,GUARDIAN,1,CHILD),List.of(SIBLING),List.of("Synthetic sibling"));
        assertPage(read(school,GUARDIAN,5,SIBLING),List.of(),List.of());
        assertPage(read(school,PEER,5,null),List.of(OTHER),List.of("Synthetic unrelated"));
        assertPage(read(school,UNLINKED,5,null),List.of(),List.of());
        denied(read(foreign,GUARDIAN,5,null));
        assertPage(read(foreign,PEER,5,null),List.of(CHILD,SIBLING,OTHER),
            List.of("Synthetic child","Synthetic sibling","Synthetic unrelated"));
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
    }

    @Test void lateExactLinkLossAfterActualLearnerRelationWaitReturnsOnlyRemainingLinkedChild()throws Exception{
        UUID school=seed(GUARDIAN),foreign=seed(PEER);
        String foreignBefore=snapshot(foreign),otherBefore=unaffected(school);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            sql(blocker,"lock table student in access exclusive mode");
            long pid=scalar(blocker,"select pg_backend_pid()");
            var pending=pool.submit(()->read(school,GUARDIAN,2,null));
            try{
                await(pid,"select g.student_id,s.display_name");
                try(var independent=db()){
                    scope(independent,school);
                    assertThat(sql(independent,"update guardian_relationship set revoked_at='2025-07-02T00:00:00Z' where school_id=? and student_id=? and subject=? and revoked_at is null",
                        school,CHILD,GUARDIAN)).isOne();
                    independent.commit();
                }
            }finally{blocker.rollback();}
            assertPage(pending.get(30,TimeUnit.SECONDS),List.of(SIBLING),List.of("Synthetic sibling"));
        }
        assertPage(read(school,GUARDIAN,2,CHILD),List.of(SIBLING),List.of("Synthetic sibling"));
        assertPage(read(school,PEER,5,null),List.of(OTHER),List.of("Synthetic unrelated"));
        assertThat(unaffected(school)).isEqualTo(otherBefore);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        try(var c=db()){
            scope(c,school);
            assertThat(scalar(c,"select count(*) from guardian_relationship where school_id=? and student_id=? and subject=? and revoked_at='2025-07-02T00:00:00Z'::timestamptz",
                school,CHILD,GUARDIAN)).isOne();
        }
    }

    @Test void lateMembershipOrSchoolLossDeniesEvenAnInitiallyEmptyPage()throws Exception{
        for(String loss:List.of("member","school")){
            UUID school=seed(GUARDIAN),foreign=seed(PEER);
            String before=snapshot(school),foreignBefore=snapshot(foreign);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                sql(blocker,"lock table student in access exclusive mode");
                long pid=scalar(blocker,"select pg_backend_pid()");
                var pending=pool.submit(()->read(school,GUARDIAN,2,loss.equals("member")?null:SIBLING));
                try{
                    await(pid,"select g.student_id,s.display_name");
                    try(var independent=db()){
                        scope(independent,school);
                        if(loss.equals("member")){
                            assertThat(sql(independent,"update school_membership set active=false where school_id=? and subject=?",school,GUARDIAN)).isOne();
                        }else{
                            assertThat(sql(independent,"update school set active=false where id=?",school)).isOne();
                        }
                        independent.commit();
                    }
                }finally{blocker.rollback();}
                denied(pending.get(30,TimeUnit.SECONDS));
            }
            assertThat(snapshot(school)).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        }
    }

    @Test void knownChildPointConfirmsOnlyExactCurrentRelationshipInItsSchool()throws Exception{
        UUID school=seed(GUARDIAN),second=seed(GUARDIAN),foreign=seed(PEER);
        try(var c=db()){
            scope(c,second);
            assertThat(sql(c,"update student set display_name='Synthetic second school child' where school_id=? and id=?",second,CHILD)).isOne();
            c.commit();
        }
        String before=snapshot(school),secondBefore=snapshot(second),foreignBefore=snapshot(foreign);
        assertPoint(point(school,GUARDIAN,CHILD),CHILD,"Synthetic child");
        assertPoint(point(school,GUARDIAN,SIBLING),SIBLING,"Synthetic sibling");
        assertPoint(point(second,GUARDIAN,CHILD),CHILD,"Synthetic second school child");
        assertPoint(point(school,PEER,OTHER),OTHER,"Synthetic unrelated");
        unavailable(point(school,GUARDIAN,OTHER),404);
        unavailable(point(school,GUARDIAN,id(4)),404);
        unavailable(point(school,UNLINKED,CHILD),404);
        unavailable(point(foreign,GUARDIAN,CHILD),403);
        unavailable(point(foreign,GUARDIAN,id(4)),403);
        unavailable(mvc.perform(get("/api/v1/schools/"+school+"/my-children/"+CHILD)
            .param("limit","1").with(jwt().jwt(j->j.subject(GUARDIAN)))),400);
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(second)).isEqualTo(secondBefore);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
    }

    @Test void knownChildPointLateLinkLossNeverReturnsSiblingOrEarlierName()throws Exception{
        UUID school=seed(GUARDIAN),foreign=seed(PEER);
        String foreignBefore=snapshot(foreign),otherBefore=unaffected(school);
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            sql(blocker,"lock table student in access exclusive mode");
            long pid=scalar(blocker,"select pg_backend_pid()");
            var pending=pool.submit(()->point(school,GUARDIAN,CHILD));
            try{
                await(pid,"child_point as materialized");
                try(var independent=db()){
                    scope(independent,school);
                    assertThat(sql(independent,"update guardian_relationship set revoked_at='2025-07-02T00:00:00Z' where school_id=? and student_id=? and subject=? and revoked_at is null",
                        school,CHILD,GUARDIAN)).isOne();
                    independent.commit();
                }
            }finally{blocker.rollback();}
            unavailable(pending.get(30,TimeUnit.SECONDS),404);
        }
        unavailable(point(school,GUARDIAN,CHILD),404);
        unavailable(point(school,GUARDIAN,id(4)),404);
        assertPoint(point(school,GUARDIAN,SIBLING),SIBLING,"Synthetic sibling");
        assertPoint(point(school,PEER,OTHER),OTHER,"Synthetic unrelated");
        assertThat(unaffected(school)).isEqualTo(otherBefore);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        try(var c=db()){
            scope(c,school);
            assertThat(scalar(c,"select count(*) from guardian_relationship where school_id=? and student_id=? and subject=? and revoked_at='2025-07-02T00:00:00Z'::timestamptz",
                school,CHILD,GUARDIAN)).isOne();
        }
    }

    @Test void knownChildPointLateMembershipOrSchoolLossDeniesEvenForAbsentChild()throws Exception{
        for(String loss:List.of("member","school")){
            UUID school=seed(GUARDIAN),foreign=seed(PEER);
            String before=snapshot(school),foreignBefore=snapshot(foreign);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                sql(blocker,"lock table student in access exclusive mode");
                long pid=scalar(blocker,"select pg_backend_pid()");
                var pending=pool.submit(()->point(school,GUARDIAN,loss.equals("member")?CHILD:id(4)));
                try{
                    await(pid,"child_point as materialized");
                    try(var independent=db()){
                        scope(independent,school);
                        if(loss.equals("member")){
                            assertThat(sql(independent,"update school_membership set active=false where school_id=? and subject=?",school,GUARDIAN)).isOne();
                        }else{
                            assertThat(sql(independent,"update school set active=false where id=?",school)).isOne();
                        }
                        independent.commit();
                    }
                }finally{blocker.rollback();}
                unavailable(pending.get(30,TimeUnit.SECONDS),403);
            }
            unavailable(point(school,GUARDIAN,CHILD),403);
            unavailable(point(school,GUARDIAN,id(4)),403);
            assertThat(snapshot(school)).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
        }
    }

    private ResultActions point(UUID school,String actor,UUID child)throws Exception{
        return mvc.perform(get("/api/v1/schools/"+school+"/my-children/"+child)
            .with(jwt().jwt(j->j.subject(actor))));
    }

    private void assertPoint(ResultActions result,UUID child,String name)throws Exception{
        var raw=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,4096);
        assertThat(raw.getHeader("Content-Range")).isNull();
        var row=json.readTree(raw.getContentAsByteArray());
        var fields=new HashSet<String>();row.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).isEqualTo(Set.of("studentId","displayName"));
        assertThat(row.get("studentId").asText()).isEqualTo(child.toString());
        assertThat(row.get("displayName").asText()).isEqualTo(name);
    }

    private void unavailable(ResultActions result,int code)throws Exception{
        var raw=result.andExpect(status().is(code)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON)).andReturn().getResponse();
        var problem=json.readTree(raw.getContentAsByteArray());
        assertThat(problem.get("status").asInt()).isEqualTo(code);
        assertThat(problem.has("studentId")).isFalse();assertThat(problem.has("displayName")).isFalse();
        assertThat(raw.getContentAsString()).doesNotContain("Synthetic child","Synthetic sibling","Synthetic unrelated");
    }

    private ResultActions read(UUID school,String actor,int limit,UUID after)throws Exception{
        var request=get("/api/v1/schools/"+school+"/my-children").param("limit",Integer.toString(limit))
            .with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)request.param("after",after.toString());
        return mvc.perform(request);
    }

    private void assertPage(ResultActions result,List<UUID> expected,List<String> names)throws Exception{
        var raw=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getContentAsByteArray().length).isBetween(1,65536);
        assertThat(raw.getHeader("Content-Range")).isNull();
        var rows=json.readTree(raw.getContentAsByteArray());
        assertThat(rows.isArray()).isTrue();assertThat(rows.size()).isEqualTo(expected.size());
        for(int i=0;i<expected.size();i++){
            JsonNode row=rows.get(i);var fields=new HashSet<String>();
            row.fieldNames().forEachRemaining(fields::add);
            assertThat(fields).isEqualTo(Set.of("studentId","displayName"));
            assertThat(row.get("studentId").asText()).isEqualTo(expected.get(i).toString());
            assertThat(row.get("displayName").asText()).isEqualTo(names.get(i));
        }
    }

    private void denied(ResultActions result)throws Exception{
        var raw=result.andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON)).andReturn().getResponse();
        var problem=json.readTree(raw.getContentAsByteArray());
        assertThat(problem.get("status").asInt()).isEqualTo(403);
        assertThat(problem.has("studentId")).isFalse();assertThat(problem.has("displayName")).isFalse();
    }

    private static UUID seed(String linked)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            scope(c,school);
            sql(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values(?,?,'Synthetic child page school','#164E63','UTC','en-IN')",
                school,"child-page-"+school);
            for(String actor:List.of(linked,UNLINKED))sql(c,"insert into school_membership(school_id,subject) values(?,?)",school,actor);
            if(linked.equals(GUARDIAN))sql(c,"insert into school_membership(school_id,subject) values(?,?)",school,PEER);
            sql(c,"insert into student(school_id,id,student_number,display_name) values(?,?,'SYN-1','Synthetic child'),(?,?,'SYN-2','Synthetic sibling'),(?,?,'SYN-3','Synthetic unrelated')",
                school,CHILD,school,SIBLING,school,OTHER);
            sql(c,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values(?,?,?,'2025-07-01T00:00:00Z'),(?,?,?,'2025-07-01T00:00:00Z'),(?,?,?,'2025-07-01T00:00:00Z')",
                school,CHILD,linked,school,SIBLING,linked,school,OTHER,PEER);
            c.commit();
        }
        return school;
    }

    private static String snapshot(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(
                coalesce((select string_agg(row_to_json(s)::text,'|' order by s.id) from student s where s.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(g)::text,'|' order by g.student_id,g.subject) from guardian_relationship g where g.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from audit_event a where a.school_id=?),''))
            """,school,school,school);
    }

    private static String unaffected(UUID school)throws Exception{
        return fingerprint(school,"""
            select md5(
                coalesce((select string_agg(row_to_json(s)::text,'|' order by s.id) from student s where s.school_id=?),'')||'/'||
                coalesce((select string_agg(row_to_json(g)::text,'|' order by g.student_id,g.subject)
                          from guardian_relationship g where g.school_id=? and not (g.student_id=? and g.subject=?)),'')||'/'||
                coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from audit_event a where a.school_id=?),''))
            """,school,school,CHILD,GUARDIAN,school);
    }
    private static String fingerprint(UUID school,String query,Object...args)throws Exception{
        try(var c=db();var p=c.prepareStatement(query)){
            scope(c,school);
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getString(1);}
        }
    }
    private static void await(long pid,String marker)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var c=db()){
            while(System.nanoTime()<deadline){
                if(scalar(c,"select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+marker+"%")>0)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("Expected exact child-page relation wait");
    }
    private static UUID id(long n){return new UUID(0xa682000000004000L,0x8000000000000000L+n);}
    private static long scalar(Connection c,String query,Object...args)throws Exception{
        try(var p=c.prepareStatement(query)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }
    private static int sql(Connection c,String query,Object...args)throws Exception{
        try(var p=c.prepareStatement(query)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            return p.executeUpdate();
        }
    }
    private static void scope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        try(var p=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
            p.setString(1,school.toString());p.execute();
        }
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
