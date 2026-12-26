package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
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
@Import(PlacementPromotionLinkTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class PlacementPromotionLinkTest {
    private static final UUID SOURCE=id(1),TARGET=id(2),LATER=id(3),SC=id(4),TC=id(5),LC=id(6),WRONG=id(7),
        DIRECT=id(8),PROMOTED=id(9),MISSING=id(10);
    private static final String ACTOR="synthetic-placement-link-actor",PEER="synthetic-placement-link-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String base(){return "/api/v1/schools/"+school;}
        String link(UUID source,UUID sourceClass,UUID student,UUID target,UUID targetClass){
            return base()+"/academic-years/"+source+"/classes/"+sourceClass+"/students/"+student+
                "/placement-provenance/promotion-link/"+target+"/"+targetClass;
        }
    }

    @Test void onlyTheKnownExactPairCanObserveTheActualPromotionNotSeparatePlacements()throws Exception{
        var f=fixture(ACTOR);var peer=fixture(PEER);var peerBefore=snapshot(peer);
        // Record an actual ordinary promotion under the existing placement policy.
        var promotion=mvc.perform(put(f.base()+"/academic-years/"+SOURCE+"/students/"+PROMOTED+"/promotion")
            .with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"targetYearId\":\""+TARGET+"\",\"targetClassId\":\""+TC+"\"}"))
            .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        var original=new com.fasterxml.jackson.databind.ObjectMapper().readTree(promotion);
        var exact=OffsetDateTime.parse(original.get("promotedAt").asText()).toInstant();
        var before=snapshot(f);
        var actual=read(f,ACTOR,SOURCE,SC,PROMOTED,TARGET,TC).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andReturn().getResponse().getContentAsString();
        var recorded=new com.fasterxml.jackson.databind.ObjectMapper().readTree(actual);
        assertThat(OffsetDateTime.parse(recorded.get("promotionRecordedAt").asText()).toInstant()).isEqualTo(exact);
        assertThat(actual).doesNotContain(SOURCE.toString(),TARGET.toString(),TC.toString(),PROMOTED.toString(),"Synthetic learner");
        for(var selection:List.of(f.link(SOURCE,SC,DIRECT,TARGET,TC),f.link(SOURCE,SC,PROMOTED,LATER,LC),
                f.link(TARGET,TC,PROMOTED,SOURCE,SC))){
            mvc.perform(get(selection).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().json("{\"promotionRecordedAt\":null}",true));
        }
        for(var selection:List.of(f.link(SOURCE,WRONG,PROMOTED,TARGET,TC),f.link(SOURCE,SC,PROMOTED,TARGET,WRONG),
                f.link(SOURCE,SC,MISSING,TARGET,TC))){
            mvc.perform(get(selection).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isNotFound())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        }
        read(peer,ACTOR,SOURCE,SC,PROMOTED,TARGET,TC).andExpect(status().isForbidden());
        read(f,ACTOR,SOURCE,SC,PROMOTED,SOURCE,SC).andExpect(status().isBadRequest());
        mvc.perform(get(f.link(SOURCE,SC,PROMOTED,TARGET,TC)).queryParam("extra","x")
            .with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isBadRequest());
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void eachExistingLiteralGrantAndExplicitModuleRemainNecessaryAfterRealWait()throws Exception{
        for(String mode:List.of("placement_provenance.read","academics.manage","students.read","module","member","missing")){
            var f=fixture(ACTOR);var peer=fixture(PEER);var before=snapshot(f);var peerBefore=snapshot(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table student_promotion in access exclusive mode");
                UUID targetClass=mode.equals("missing")?WRONG:TC;
                var pending=pool.submit(()->read(f,ACTOR,SOURCE,SC,DIRECT,TARGET,targetClass).andReturn().getResponse());
                try{
                    await(observer,pid,pending);
                    switch(mode){
                        case "module"->exec(blocker,"update school_module_setting set enabled=false where school_id=? and module_key='placement_provenance'",f.school());
                        case "member"->exec(blocker,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                        default->exec(blocker,"delete from role_permission where school_id=? and role_id=? and permission=?",
                            f.school(),f.role(),mode.equals("missing")?"placement_provenance.read":mode);
                    }
                    blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(403);
                assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).isEmpty();
            }
            read(f,ACTOR,SOURCE,SC,DIRECT,TARGET,TC).andExpect(status().isForbidden());
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions read(Fixture f,String actor,UUID source,UUID sourceClass,UUID student,UUID target,UUID targetClass)throws Exception{
        return mvc.perform(get(f.link(source,sourceClass,student,target,targetClass)).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic link school','#164E63','UTC','en-IN',false)",school,"synth-link-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'placement_provenance',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic link reviewer')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String grant:List.of("placement_provenance.read","academics.manage","students.read"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            exec(c,"""
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                (?,?,'Synthetic original',current_date-120,current_date-30),
                (?,?,'Synthetic successor',current_date-29,current_date+280),
                (?,?,'Synthetic separate later',current_date+281,current_date+630)
                """,school,SOURCE,school,TARGET,school,LATER);
            for(var row:List.of(List.of(SOURCE,SC),List.of(TARGET,TC),List.of(LATER,LC),List.of(SOURCE,WRONG)))
                exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A')",
                    school,row.get(0),row.get(1),"Synthetic class "+row.get(1));
            for(UUID student:List.of(DIRECT,PROMOTED)){
                exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYN-"+student);
                exec(c,"insert into student_placement(school_id,year_id,class_id,student_id) values (?,?,?,?)",school,SOURCE,SC,student);
            }
            exec(c,"insert into student_placement(school_id,year_id,class_id,student_id) values (?,?,?,?),(?,?,?,?)",
                school,TARGET,TC,DIRECT,school,LATER,LC,PROMOTED);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var output=new ArrayList<String>();
            for(String table:List.of("student","student_placement","student_promotion","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();output.add(r.getString(1));}
                }
            }
            return List.copyOf(output);
        }
    }
    private static void await(Connection observer,long blocker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike '%select pr.promoted_at as promotion_recorded_at%'",blocker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected exact link observation wait");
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
    private static UUID id(int n){return UUID.fromString("a1860000-0000-4000-8000-%012d".formatted(n));}
}
