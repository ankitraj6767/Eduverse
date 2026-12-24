package com.eduverse;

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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SchoolAssetReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolAssetReadCurrentAuthorityTest {
    private static final UUID CAT=id(1),DISABLED=id(2),FIRST=id(3),RETIRED=id(4),MISSING=id(5),EVENT1=id(6),EVENT2=id(7);
    private static final String READER="synthetic-asset-current-reader",MANAGER="synthetic-asset-current-manager",PEER="synthetic-asset-current-peer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role){
        String root(){return "/api/v1/schools/"+school+"/inventory/assets/categories";}
        String items(UUID category){return root()+"/"+category+"/items";}
    }

    @Test void exactDisabledCategoryRetiredRecordAndRecordedHistoryRemainReadableOnlyUnderReadGrant()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        categories(f,READER,null,1).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(CAT.toString()));
        categories(f,READER,CAT,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(DISABLED.toString())).andExpect(jsonPath("$[0].enabled").value(false));
        categories(f,READER,DISABLED,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        list(f,READER,DISABLED,null,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        list(f,READER,DISABLED,FIRST,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(RETIRED.toString())).andExpect(jsonPath("$[0].state").value("RETIRED"));
        detail(f,READER,DISABLED,RETIRED).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.categoryId").value(DISABLED.toString())).andExpect(jsonPath("$.tag").value("SYNTH-RETIRED"))
            .andExpect(jsonPath("$.label").value("Synthetic retired "+READER)).andExpect(jsonPath("$.categoryLabel").value("Synthetic original category"))
            .andExpect(jsonPath("$.state").value("RETIRED")).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.registeredOn").value("2025-01-01"));
        history(f,READER,DISABLED,RETIRED,0,1).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(EVENT1.toString()))
            .andExpect(jsonPath("$[0].assetRevision").value(1)).andExpect(jsonPath("$[0].beforeState").value("AVAILABLE"))
            .andExpect(jsonPath("$[0].afterState").value("OUT_OF_SERVICE"));
        history(f,READER,DISABLED,RETIRED,1,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(EVENT2.toString())).andExpect(jsonPath("$[0].assetRevision").value(2))
            .andExpect(jsonPath("$[0].afterState").value("RETIRED")).andExpect(jsonPath("$[0].actorSubject").doesNotExist());
        history(f,READER,DISABLED,RETIRED,2,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        detail(f,READER,CAT,RETIRED).andExpect(status().isNotFound());
        detail(f,READER,DISABLED,MISSING).andExpect(status().isNotFound());
        history(f,READER,DISABLED,MISSING,0,10).andExpect(status().isNotFound());
        list(f,READER,MISSING,null,10).andExpect(status().isNotFound());
        for(String actor:List.of(MANAGER,PEER)){
            categories(f,actor,null,10).andExpect(status().isForbidden());
            list(f,actor,DISABLED,null,10).andExpect(status().isForbidden());
            detail(f,actor,DISABLED,RETIRED).andExpect(status().isForbidden());
            history(f,actor,DISABLED,RETIRED,0,10).andExpect(status().isForbidden());
        }
        detail(peer,PEER,DISABLED,RETIRED).andExpect(status().isOk()).andExpect(jsonPath("$.label").value("Synthetic retired "+PEER));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realCategoryAssetAndEventWaitsReproveCurrentReadBeforeSuccessOrMissing()throws Exception{
        for(String gate:List.of("categories","missingCategory","list","detail","missingAsset","historyRow","historyMissing","historyEvents")){
            var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                switch(gate){
                    case "categories","missingCategory"->{
                        exec(blocker,"lock table school_asset_category in access exclusive mode");
                        marker="%from school_asset_category%";
                    }
                    case "historyRow"->{
                        exec(blocker,"select id from school_asset where school_id=? and category_id=? and id=? for update",f.school(),DISABLED,RETIRED);
                        marker="%from school_asset%for share%";
                    }
                    case "historyEvents"->{
                        exec(blocker,"lock table school_asset_state_event in access exclusive mode");
                        marker="%from school_asset_state_event%";
                    }
                    default->{
                        exec(blocker,"lock table school_asset in access exclusive mode");
                        marker="%from school_asset%";
                    }
                }
                var pending=pool.submit(()->switch(gate){
                    case "categories"->categories(f,READER,null,10).andReturn().getResponse();
                    case "missingCategory"->list(f,READER,MISSING,null,10).andReturn().getResponse();
                    case "list"->list(f,READER,DISABLED,FIRST,1).andReturn().getResponse();
                    case "historyRow","historyEvents"->history(f,READER,DISABLED,RETIRED,0,10).andReturn().getResponse();
                    case "historyMissing"->history(f,READER,DISABLED,MISSING,0,10).andReturn().getResponse();
                    case "missingAsset"->detail(f,READER,DISABLED,MISSING).andReturn().getResponse();
                    default->detail(f,READER,DISABLED,RETIRED).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "detail","historyRow"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                            case "historyEvents","categories"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());
                            case "historyMissing"->exec(c,"update school set active=false where id=?",f.school());
                            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='inventory.assets.read'",f.school(),f.role());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic retired","SYNTH-RETIRED","assetRevision","beforeState");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions categories(Fixture f,String actor,UUID after,int limit)throws Exception{
        var r=get(f.root()).queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)r.queryParam("after",after.toString());return mvc.perform(r);
    }
    private ResultActions list(Fixture f,String actor,UUID cat,UUID after,int limit)throws Exception{
        var r=get(f.items(cat)).queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor)));
        if(after!=null)r.queryParam("after",after.toString());return mvc.perform(r);
    }
    private ResultActions detail(Fixture f,String actor,UUID cat,UUID asset)throws Exception{
        return mvc.perform(get(f.items(cat)+"/"+asset).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions history(Fixture f,String actor,UUID cat,UUID asset,long after,int limit)throws Exception{
        return mvc.perform(get(f.items(cat)+"/"+asset+"/state-events").queryParam("after",Long.toString(after))
            .queryParam("limit",Integer.toString(limit)).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String reader)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),manager=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic recorded asset','#164E63','UTC','en-IN',false)",school,"synth-asset-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'inventory',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,reader,school,MANAGER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reader'),(?,?,'Synthetic manager')",school,role,school,manager);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,reader,role,school,MANAGER,manager);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'inventory.assets.read'),(?,?,'inventory.assets.manage')",school,role,school,manager);
            exec(c,"insert into school_asset_category(school_id,id,code,label,enabled,revision) values (?,?,'FIRST','Synthetic current',true,0),(?,?,'DISABLED','Synthetic renamed category',false,2)",school,CAT,school,DISABLED);
            exec(c,"insert into school_asset(school_id,category_id,id,tag,label,category_label,state,registered_on,revision) values (?,?,?,'SYNTH-FIRST','Synthetic first','Synthetic original category','AVAILABLE',date '2025-01-01',0),(?,?,?,'SYNTH-RETIRED',?,'Synthetic original category','RETIRED',date '2025-01-01',2)",school,DISABLED,FIRST,school,DISABLED,RETIRED,"Synthetic retired "+reader);
            exec(c,"insert into school_asset_state_event(school_id,category_id,asset_id,id,operation_id,actor_subject,asset_revision,before_state,after_state,changed_on,changed_at) values (?,?,?,?,?,?,1,'AVAILABLE','OUT_OF_SERVICE',date '2025-01-02',cast('2025-01-02T01:00:00Z' as timestamptz)),(?,?,?,?,?,?,2,'OUT_OF_SERVICE','RETIRED',date '2025-01-03',cast('2025-01-03T01:00:00Z' as timestamptz))",school,DISABLED,RETIRED,EVENT1,id(8),MANAGER,school,DISABLED,RETIRED,EVENT2,id(9),MANAGER);
            c.commit();
        }
        return new Fixture(school,role);
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_asset_category","school_asset","school_asset_state_event","audit_event")){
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected asset read wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1940000-0000-4000-8000-%012d".formatted(n));}
}
