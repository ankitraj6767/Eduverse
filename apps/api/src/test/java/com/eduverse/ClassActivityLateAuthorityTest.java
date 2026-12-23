package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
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

/** Late current authority on the unchanged V124 group-level day route. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ClassActivityLateAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ClassActivityLateAuthorityTest {
    private static final UUID YEAR=id(1), CLASS=id(2);
    private static final String ACTOR="synthetic-daily-activity-late-authority";
    private static final String READ="class_activities.read", RECORD="class_activities.record";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic daily group activity only");};}}
    record Fixture(UUID school,UUID role,LocalDate day){
        String path(){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/activity-log/"+day;}
    }

    @Test void dailyReadWaitingOnCategoryTableDeniesLostCurrentRoleOrMembership()throws Exception{
        for(String lost:List.of(READ,"membership")){
            var f=fixture(true);
            try(var c=db()){
                exec(c,"insert into school_class_activity(school_id,year_id,class_id,activity_on,category,id) values (?,?,?,?,'ART',?)",
                    f.school(),YEAR,CLASS,f.day(),UUID.randomUUID());
            }
            read(f).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.categories.length()").value(1)).andExpect(jsonPath("$.categories[0]").value("ART"));
            var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table school_class_activity in access exclusive mode");
                var pending=pool.submit(()->read(f).andReturn().getResponse());
                try{
                    await(blocker,"from school_class_activity");
                    lose(f,lost);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                assertThat(response.getContentAsString()).doesNotContain("ART","categories",ACTOR);
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    @Test void dailyRecordRollsBackAfterActualInsertOrAuditWaitAndLostJointGrants()throws Exception{
        // Both native grants must coexist: loss of READ at a late audit wait,
        // and loss of RECORD before a blocked insertion are both denied.
        for(String lost:List.of(RECORD,READ,"membership")){
            var f=fixture(true);var before=snapshot(f);
            boolean insertWait=lost.equals(RECORD);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,insertWait?"lock table school_class_activity in access exclusive mode":"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->record(f,"STORY_TIME").andReturn().getResponse());
                try{
                    await(blocker,insertWait?"insert into school_class_activity":"insert into audit_event");
                    lose(f,lost);
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                // Spring ProblemDetail may echo the caller-known URI as
                // instance. That is not disclosure of the stored category.
                var problem=new com.fasterxml.jackson.databind.ObjectMapper().readTree(response.getContentAsString());
                assertThat(problem.isObject()).isTrue();
                assertThat(problem.path("status").asInt()).isEqualTo(403);
                assertThat(problem.path("instance").asText()).isEqualTo(f.path()+"/STORY_TIME");
                var fields=new java.util.HashSet<String>();
                problem.fieldNames().forEachRemaining(fields::add);
                assertThat(java.util.Set.of("type","title","status","detail","instance").containsAll(fields)).isTrue();
                ((com.fasterxml.jackson.databind.node.ObjectNode)problem).remove("instance");
                assertThat(problem.toString()).doesNotContain("STORY_TIME","categories",ACTOR);
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    @Test void exactReplayStillNoAdditionalAuditButCannotSucceedAfterLateAuthorityLoss()throws Exception{
        var f=fixture(true);
        record(f,"MUSIC").andExpect(status().isNoContent()).andExpect(header().string("Cache-Control","no-store"));
        var before=snapshot(f);
        record(f,"MUSIC").andExpect(status().isNoContent());
        assertThat(snapshot(f)).isEqualTo(before);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_class_activity a join audit_event e on e.school_id=a.school_id and e.resource_id=a.id where a.school_id=? and a.year_id=? and a.class_id=? and a.activity_on=? and a.category='MUSIC' and e.action='class.activity.recorded' and e.actor_subject=?",
                f.school(),YEAR,CLASS,f.day(),ACTOR)).isEqualTo(1);
        }
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"lock table school_class_activity in access exclusive mode");
            var pending=pool.submit(()->record(f,"MUSIC").andReturn().getResponse());
            try{
                await(blocker,"insert into school_class_activity");
                lose(f,RECORD);
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);
        read(f).andExpect(status().isOk()).andExpect(jsonPath("$.categories.length()").value(1))
            .andExpect(jsonPath("$.categories[0]").value("MUSIC"));
    }

    private ResultActions read(Fixture f)throws Exception{
        return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(ACTOR))));
    }
    private ResultActions record(Fixture f,String category)throws Exception{
        return mvc.perform(put(f.path()+"/"+category).contentType("application/json").content("{}")
            .with(jwt().jwt(j->j.subject(ACTOR))));
    }
    private static Fixture fixture(boolean record)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic late group activity','#164E63','Pacific/Kiritimati','en-IN',false)",school,"synthetic-daily-activity-"+school);
            LocalDate day;
            try(var statement=c.prepareStatement("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date");var rows=statement.executeQuery()){
                rows.next();day=rows.getObject(1,LocalDate.class).minusDays(1);
            }
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,day.minusDays(30),day.plusDays(30));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'class_activities',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic group role')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,READ);
            if(record)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,RECORD);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ACTOR);
            c.commit();return new Fixture(school,role,day);
        }
    }
    private static void lose(Fixture f,String lost)throws Exception{
        try(var c=db()){
            if(lost.equals("membership"))exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
            else exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new java.util.ArrayList<String>();
            for(String table:List.of("school_class_activity","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());
                    try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a1480000-0000-4000-8000-%012d".formatted(n));}
}
