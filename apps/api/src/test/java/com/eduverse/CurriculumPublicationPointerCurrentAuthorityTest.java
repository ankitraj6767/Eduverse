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
@Import(CurriculumPublicationPointerCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class CurriculumPublicationPointerCurrentAuthorityTest {
    private static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SUBJECT=id(4),MISSING=id(5);
    private static final String AUTHOR="synthetic-curriculum-pointer-edit",READER="synthetic-curriculum-pointer-reader",
        PUBLISHER="synthetic-curriculum-pointer-publisher",NO_ACAD="synthetic-curriculum-pointer-no-acad",PEER="synthetic-curriculum-pointer-peer";
    private static final List<String> ORIGINAL=List.of("Describe a Café setting","Compare fictional shapes");
    private static final List<String> NEXT=List.of("Explain a neutral example","Compare three fictional patterns");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID publisherRole){
        String route(UUID subject){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+TERM+"/classes/"+CLASS+"/subjects/"+subject+"/curriculum-objectives";}
    }

    @Test void exactPointerHidesTextAndWithdrawPreservesDraftAndImmutableSnapshots()throws Exception{
        var f=fixture(AUTHOR);var peer=fixture(PEER);var peerBefore=stored(peer);
        read(f,SUBJECT,"publication-pointer",PUBLISHER).andExpect(status().isNotFound());
        UUID previous=publishedOriginal(f);
        UUID latest=UUID.fromString(json.readTree(write(f,SUBJECT,AUTHOR,2,NEXT)
            .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("snapshotId").asText());
        var before=stored(f);var oldSnapshot=snapshotDigest(f,previous);var newSnapshot=snapshotDigest(f,latest);
        for(String actor:List.of(AUTHOR,READER,NO_ACAD,PEER))
            read(f,SUBJECT,"publication-pointer",actor).andExpect(status().isForbidden());
        read(peer,SUBJECT,"publication-pointer",AUTHOR).andExpect(status().isForbidden());
        read(f,MISSING,"publication-pointer",PUBLISHER).andExpect(status().isNotFound()).andExpect(content().string(""));
        mvc.perform(get(f.route(SUBJECT)+"/publication-pointer").queryParam("extra","x")
            .with(jwt().jwt(j->j.subject(PUBLISHER)))).andExpect(status().isBadRequest());
        pointer(f,latest,previous,3,true);
        assertThat(stored(f)).isEqualTo(before);
        visibility(f,SUBJECT,"withdraw",3,latest).andExpect(status().isConflict());
        visibility(f,SUBJECT,"withdraw",2,previous).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(before);
        visibility(f,SUBJECT,"withdraw",3,previous).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$.snapshotId").value(previous.toString())).andExpect(jsonPath("$.revision").value(4));
        pointer(f,latest,null,4,false);
        read(f,SUBJECT,"published",READER).andExpect(status().isNotFound());
        read(f,SUBJECT,"draft",AUTHOR).andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(latest.toString()))
            .andExpect(jsonPath("$.objectives[0]").value(NEXT.get(0)));
        assertThat(snapshotDigest(f,previous)).isEqualTo(oldSnapshot);
        assertThat(snapshotDigest(f,latest)).isEqualTo(newSnapshot);
        try(var c=db()){
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='curriculum.objectives.withdrawn' and actor_subject=? and resource_id=? and target_resource_id=?",
                f.school(),PUBLISHER,previous,SUBJECT)).isOne();
        }
        var after=stored(f);
        visibility(f,SUBJECT,"withdraw",3,previous).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(after);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void exactPointerDeniesAfterActualWaitEvenOnAbsentTuple()throws Exception{
        for(String mode:List.of("publish","academics","module","member","missing")){
            var f=fixture(AUTHOR);var peer=fixture(PEER);publishedOriginal(f);
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_objective_pointer in access exclusive mode");
                UUID subject=mode.equals("missing")?MISSING:SUBJECT;
                var pending=pool.submit(()->read(f,subject,"publication-pointer",PUBLISHER).andReturn().getResponse());
                try{await(observer,pid,"%select draft_id,published_id,revision from school_objective_pointer%",pending);
                    lose(blocker,f,mode);blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(403);
                assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void realAuditWaitRollsBackBothVisibilityTransitionsOnLateCurrentAuthorityLoss()throws Exception{
        for(String action:List.of("publish","withdraw"))for(String mode:List.of("publish","academics","module","member")){
            var f=fixture(AUTHOR);var peer=fixture(PEER);
            UUID snapshot=action.equals("withdraw")?publishedOriginal(f):UUID.fromString(json.readTree(
                write(f,SUBJECT,AUTHOR,0,ORIGINAL).andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("snapshotId").asText());
            int revision=action.equals("withdraw")?2:1;
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->visibility(f,SUBJECT,action,revision,snapshot).andReturn().getResponse());
                try{await(observer,pid,"%insert into audit_event%",pending);
                    lose(blocker,f,mode);blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(action+" "+mode).isEqualTo(403);
                var problem=json.readTree(result.getContentAsString());
                var expected=json.createObjectNode().put("type","about:blank").put("title","Forbidden")
                    .put("status",403).put("instance",f.route(SUBJECT)+"/"+action);
                assertThat(problem).as(action+" "+mode+" generic problem").isEqualTo(expected);
                assertThat(result.getContentAsString()).doesNotContain(snapshot.toString(),"snapshotId",ORIGINAL.get(0),ORIGINAL.get(1));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private void pointer(Fixture f,UUID draft,UUID published,int revision,boolean canWithdraw)throws Exception{
        String body=json.createObjectNode().put("draftId",draft.toString()).put("publishedId",published==null?null:published.toString())
            .put("revision",revision).put("canWithdraw",canWithdraw).toString();
        read(f,SUBJECT,"publication-pointer",PUBLISHER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().json(body,true));
    }
    private ResultActions visibility(Fixture f,UUID subject,String action,int revision,UUID snapshot)throws Exception{
        return mvc.perform(post(f.route(subject)+"/"+action).with(jwt().jwt(j->j.subject(PUBLISHER))).contentType("application/json")
            .content("{\"expectedRevision\":"+revision+",\"snapshotId\":\""+snapshot+"\"}"));
    }
    private static void lose(Connection c,Fixture f,String mode)throws Exception{
        switch(mode){
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),PUBLISHER);
            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='curriculum_objectives'",f.school());
            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.publisherRole(),
                mode.equals("academics")?"academics.read":"curriculum_objectives.publish");
        }
    }

    private UUID publishedOriginal(Fixture f)throws Exception{
        var created=write(f,SUBJECT,AUTHOR,0,List.of("  Describe a Cafe\u0301 setting  ",ORIGINAL.get(1)))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1)).andReturn().getResponse();
        UUID snapshot=UUID.fromString(json.readTree(created.getContentAsString()).path("snapshotId").asText());
        mvc.perform(post(f.route(SUBJECT)+"/publish").with(jwt().jwt(j->j.subject(PUBLISHER))).contentType("application/json")
            .content("{\"expectedRevision\":1,\"snapshotId\":\""+snapshot+"\"}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        return snapshot;
    }
    private ResultActions write(Fixture f,UUID subject,String actor,int revision,List<String> text)throws Exception{
        return mvc.perform(put(f.route(subject)+"/draft").with(jwt().jwt(j->j.subject(actor))).contentType("application/json")
            .content("{\"expectedRevision\":"+revision+",\"objectives\":"+json.writeValueAsString(text)+"}"));
    }
    private ResultActions read(Fixture f,UUID subject,String kind,String actor)throws Exception{
        return mvc.perform(get(f.route(subject)+"/"+kind).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),reader=UUID.randomUUID(),pub=UUID.randomUUID(),withoutAcad=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic curriculum objective','#164E63','UTC','en-IN',false)",school,"synth-curriculum-ptr-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'curriculum_objectives',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?),(?,?)",school,actor,school,READER,school,PUBLISHER,school,NO_ACAD);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic draft'),(?,?,'Synthetic read'),(?,?,'Synthetic publish'),(?,?,'Synthetic no academics')",school,role,school,reader,school,pub,school,withoutAcad);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?),(?,?,?)",school,actor,role,school,READER,reader,school,PUBLISHER,pub,school,NO_ACAD,withoutAcad);
            for(UUID selected:List.of(role,reader,pub))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.read')",school,selected);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'curriculum_objectives.draft'),(?,?,'curriculum_objectives.read'),(?,?,'curriculum_objectives.publish'),(?,?,'curriculum_objectives.publish')",school,role,school,reader,school,pub,school,withoutAcad);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-06-30')",school,YEAR,TERM);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
            c.commit();
        }
        return new Fixture(school,pub);
    }
    private static String snapshotDigest(Fixture f,UUID snapshot)throws Exception{
        try(var c=db();var p=c.prepareStatement("select to_jsonb(x)::text from school_objective_snapshot x where school_id=? and id=?")){
            p.setObject(1,f.school());p.setObject(2,snapshot);try(var r=p.executeQuery()){r.next();return r.getString(1);}
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_objective_pointer","school_objective_snapshot","academic_year","academic_term","academic_class","academic_subject","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected objective draft wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1990000-0000-4000-8000-%012d".formatted(n));}
}
