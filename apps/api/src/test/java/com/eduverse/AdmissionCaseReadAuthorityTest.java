package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(AdmissionCaseReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AdmissionCaseReadAuthorityTest {
    private static final UUID PIPELINE=UUID.fromString("a1790000-8f27-4018-8000-000000000001"),
        FIRST=UUID.fromString("a1790000-8f27-4018-8000-000000000002"),
        SECOND=UUID.fromString("a1790000-8f27-4018-8000-000000000003"),
        MISSING=UUID.fromString("a1790000-8f27-4018-8000-000000000004");
    private static final String READER="synthetic-case-read",PEER="synthetic-case-peer",NO_READ="synthetic-case-transition-only";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic admission case read identities only");};}
    }
    record Fixture(UUID school,UUID role,String actor,String label){
        String root(){return "/api/v1/schools/"+school+"/admission-cases";}
    }

    @Test void unchangedExactListPointAndHistoryReadScopeAndPaging()throws Exception{
        var f=fixture(READER,"Cedar");var peer=fixture(PEER,"Willow");
        var before=snapshot(f);var peerBefore=snapshot(peer);
        request(f,READER,"?limit=1").andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].length()").value(8))
            .andExpect(jsonPath("$[0].id").value(FIRST.toString()))
            .andExpect(jsonPath("$[0].applicantName").value("Synthetic Cedar first"))
            .andExpect(jsonPath("$[0].reference").value("cedar-first"));
        request(f,READER,"?limit=1&after="+FIRST).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(SECOND.toString()));
        request(f,READER,"?limit=1&after="+SECOND).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        request(f,READER,"/"+FIRST).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(8)).andExpect(jsonPath("$.pipelineId").value(PIPELINE.toString()))
            .andExpect(jsonPath("$.applicantName").value("Synthetic Cedar first"))
            .andExpect(jsonPath("$.stageKey").value("review")).andExpect(jsonPath("$.stageLabel").value("Review"))
            .andExpect(jsonPath("$.outcome").value("OPEN")).andExpect(jsonPath("$.revision").value(1));
        request(peer,PEER,"/"+FIRST).andExpect(status().isOk())
            .andExpect(jsonPath("$.applicantName").value("Synthetic Willow first"));
        request(f,READER,"/"+FIRST+"/history?limit=1").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].revision").value(0)).andExpect(jsonPath("$[0].nextStage").value("entry"))
            .andExpect(jsonPath("$[0].actorSubject").doesNotExist());
        request(f,READER,"/"+FIRST+"/history?limit=1&after=0").andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].length()").value(4))
            .andExpect(jsonPath("$[0].revision").value(1)).andExpect(jsonPath("$[0].previousStage").value("entry"))
            .andExpect(jsonPath("$[0].nextStage").value("review"));
        request(f,READER,"/"+FIRST+"/history?limit=1&after=1").andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        request(f,READER,"/"+MISSING).andExpect(status().isNotFound());
        request(f,READER,"/"+MISSING+"/history").andExpect(status().isNotFound());
        for(String suffix:List.of("","/"+FIRST,"/"+FIRST+"/history")){
            request(f,NO_READ,suffix).andExpect(status().isForbidden());
            request(peer,READER,suffix).andExpect(status().isForbidden());
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void lateRoleAndMemberLossAfterActualListAndPointRelationWaitDeniesEvenEmptyOrMissing()throws Exception{
        for(String suffix:List.of("?limit=1","?limit=1&after="+SECOND,"/"+FIRST,"/"+MISSING)){
            var f=fixture(READER,"Cedar");var peer=fixture(PEER,"Willow");
            var before=snapshot(f);var peerBefore=snapshot(peer);
            blockedRead(f,suffix,"admission_stage","%from admission_case a join admission_stage%",suffix.contains("after=")||suffix.contains(MISSING.toString())?"member":"read");
            assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void historyCurrentAuthorityAfterBothCaseLookupAndHistoryRelationWait()throws Exception{
        for(boolean lookup:List.of(false,true)){
            for(boolean empty:List.of(false,true)){
                var f=fixture(READER,"Cedar");var peer=fixture(PEER,"Willow");
                var before=snapshot(f);var peerBefore=snapshot(peer);
                String suffix=lookup?(empty?"/"+MISSING+"/history":"/"+FIRST+"/history"):
                    "/"+FIRST+"/history?limit=1&after="+(empty?1:0);
                blockedRead(f,suffix,lookup?"admission_stage":"admission_case_history",
                    lookup?"%from admission_case a join admission_stage%":"%select revision,previous_stage,next_stage,occurred_at from admission_case_history%",
                    lookup?"member":"school");
                assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
            }
        }
    }

    private void blockedRead(Fixture f,String suffix,String table,String marker,String loss)throws Exception{
        try(var blocker=owner();var observer=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            // Owner-only synthetic table lock forces the actual ordinary read,
            // without introducing production relation/row locks or changing rows.
            exec(blocker,"lock table "+table+" in access exclusive mode");
            var pending=pool.submit(()->request(f,f.actor(),suffix).andReturn().getResponse());
            try{
                await(observer,pid,marker,pending);
                try(var c=owner()){
                    switch(loss){
                        case "read" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='admissions.read'",f.school(),f.role());
                        case "member" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
                        case "school" -> exec(c,"update school set active=false where id=?",f.school());
                        default -> throw new AssertionError(loss);
                    }
                }
            }finally{blocker.rollback();}
            var response=pending.get(30,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getHeader("Cache-Control")).contains("no-store");
            assertThat(response.getContentAsString()).doesNotContain("Synthetic Cedar", "cedar-first","applicantName","previousStage","nextStage");
        }
    }

    private ResultActions request(Fixture f,String actor,String suffix)throws Exception{
        return mvc.perform(get(f.root()+suffix).with(jwt().jwt(j->j.subject(actor))));
    }

    private static Fixture fixture(String actor,String label)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),other=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic case read school','#123456','UTC','en-IN')",school,"synth-case-read-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,NO_READ);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic case reader'),(?,?,'Synthetic transition only')",school,role,school,other);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,NO_READ,other);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'admissions.read'),(?,?,'admissions.transition')",school,role,school,other);
            exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,PIPELINE);
            exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values "+
                "(?,?,'entry','Entry',true,'OPEN',0),(?,?,'review','Review',false,'OPEN',1),(?,?,'admitted','Admitted',false,'ADMITTED',2)",school,PIPELINE,school,PIPELINE,school,PIPELINE);
            exec(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values (?,?,'entry','review'),(?,?,'review','admitted')",school,PIPELINE,school,PIPELINE);
            String prefix=label.toLowerCase(java.util.Locale.ROOT);
            exec(c,"insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision) values "+
                "(?,?,?,?,?,'review',1),(?,?,?,?,?,'entry',0)",school,FIRST,PIPELINE,prefix+"-first","Synthetic "+label+" first",school,SECOND,PIPELINE,prefix+"-second","Synthetic "+label+" second");
            exec(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage) values "+
                "(?,?,0,?,null,'entry'),(?,?,1,?,'entry','review'),(?,?,0,?,null,'entry')",school,FIRST,actor,school,FIRST,actor,school,SECOND,actor);
            c.commit();
        }
        return new Fixture(school,role,actor,label);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("admission_case","admission_case_history","audit_event")){
            try(var c=owner();var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
            }
        }
        return List.copyOf(result);
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected admission case read wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
}
