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
@Import(AssetRenameCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AssetRenameCurrentAuthorityTest {
    private static final UUID CAT=id(1),OTHER_CAT=id(2),AVAILABLE=id(3),OUT=id(4),RETIRED=id(5),MISSING=id(6);
    private static final String MANAGER="synthetic-asset-label-manager",READER="synthetic-asset-label-reader",PEER="synthetic-asset-label-peer";
    private static final String CORRECTED="Synthetic corrected label";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}

    record Fixture(UUID school,UUID role,String actor){
        String item(UUID category,UUID asset){return "/api/v1/schools/"+school+"/inventory/assets/categories/"+category+"/items/"+asset;}
    }

    @Test void exactNonretiredLabelCasKeepsRecordedIdentityStateAndHistory()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        rename(f,READER,CAT,AVAILABLE,0).andExpect(status().isForbidden());
        rename(peer,MANAGER,CAT,AVAILABLE,0).andExpect(status().isForbidden());
        rename(f,MANAGER,OTHER_CAT,AVAILABLE,0).andExpect(status().isNotFound());
        rename(f,MANAGER,CAT,RETIRED,2).andExpect(status().isConflict());
        for(UUID asset:List.of(AVAILABLE,OUT)){
            long revision=asset.equals(AVAILABLE)?0:1;
            String state=asset.equals(AVAILABLE)?"AVAILABLE":"OUT_OF_SERVICE";
            String tag=asset.equals(AVAILABLE)?"SYNTH-AVAILABLE":"SYNTH-OUT";
            // A manage-only actor continues to be allowed to write, not read.
            mvc.perform(get(f.item(CAT,asset)).with(jwt().jwt(j->j.subject(MANAGER))))
                .andExpect(status().isForbidden());
            rename(f,MANAGER,CAT,asset,revision).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$.id").value(asset.toString())).andExpect(jsonPath("$.revision").value(revision+1));
            rename(f,MANAGER,CAT,asset,revision).andExpect(status().isConflict());
            mvc.perform(get(f.item(CAT,asset)).with(jwt().jwt(j->j.subject(READER))))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(8)).andExpect(jsonPath("$.id").value(asset.toString()))
                .andExpect(jsonPath("$.categoryId").value(CAT.toString())).andExpect(jsonPath("$.tag").value(tag))
                .andExpect(jsonPath("$.label").value(CORRECTED)).andExpect(jsonPath("$.categoryLabel").value("Synthetic original category"))
                .andExpect(jsonPath("$.state").value(state)).andExpect(jsonPath("$.registeredOn").value("2025-01-01"))
                .andExpect(jsonPath("$.revision").value(revision+1));
            try(var c=db()){
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and actor_subject=? and action='inventory.assets.renamed'",
                    f.school(),asset,CAT,MANAGER)).isOne();
            }
        }
        var after=stored(f);
        assertThat(after.get(0)).isEqualTo(before.get(0)); // category metadata
        assertThat(after.get(2)).isEqualTo(before.get(2)); // immutable recorded state events
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void realAssetRowWaitRechecksCurrentManageBeforeExistingOrMissing()throws Exception{
        for(String mode:List.of("grant","member","module","missing")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_asset in access exclusive mode");
                UUID selected=mode.equals("missing")?MISSING:AVAILABLE;
                var pending=pool.submit(()->rename(f,MANAGER,CAT,selected,0).andReturn().getResponse());
                try{
                    await(observer,pid,"%from school_asset where school_id=%for update%",pending);
                    lose(blocker,f,mode);
                    blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(403);
                assertThat(result.getContentAsString()).doesNotContain(CORRECTED,"SYNTH-AVAILABLE","revision");
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void realAuditWaitRollsBackLabelRevisionAndAuditOnCurrentAuthorityLoss()throws Exception{
        for(String mode:List.of("grant","member","module")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->rename(f,MANAGER,CAT,AVAILABLE,0).andReturn().getResponse());
                try{
                    // The transaction has passed row CAS, updated the private
                    // label and reached its actual blocked audit insert.
                    await(observer,pid,"%insert into audit_event%",pending);
                    lose(blocker,f,mode);
                    blocker.commit();
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).as(mode).isEqualTo(403);
                assertThat(result.getContentAsString()).doesNotContain(CORRECTED,"SYNTH-AVAILABLE","revision");
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_asset where school_id=? and category_id=? and id=? and label='Synthetic original label' and revision=0 and state='AVAILABLE'",
                    f.school(),CAT,AVAILABLE)).isOne();
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and action='inventory.assets.renamed'",f.school(),AVAILABLE)).isZero();
            }
        }
    }

    private ResultActions rename(Fixture f,String actor,UUID category,UUID asset,long revision)throws Exception{
        return mvc.perform(put(f.item(category,asset)+"/label").with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content("""
                {"label":"  Synthetic corrected label  ","expectedRevision":%d}
                """.formatted(revision)));
    }

    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),reader=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic asset school','#164E63','UTC','en-IN',false)",school,"synth-asset-label-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'inventory',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,actor,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,actor,role,school,READER,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'inventory.assets.manage'),(?,?,'inventory.assets.read')",school,role,school,reader);
            exec(c,"insert into school_asset_category(school_id,id,code,label,enabled,revision) values (?,?,'ASSET','Synthetic current category',false,1),(?,?,'OTHER','Synthetic other category',true,0)",school,CAT,school,OTHER_CAT);
            exec(c,"""
                insert into school_asset(school_id,category_id,id,tag,label,category_label,state,registered_on,revision)
                values (?,?,?,'SYNTH-AVAILABLE','Synthetic original label','Synthetic original category','AVAILABLE',date '2025-01-01',0),
                       (?,?,?,'SYNTH-OUT','Synthetic original label','Synthetic original category','OUT_OF_SERVICE',date '2025-01-01',1),
                       (?,?,?,'SYNTH-RETIRED','Synthetic original label','Synthetic original category','RETIRED',date '2025-01-01',2)
                """,school,CAT,AVAILABLE,school,CAT,OUT,school,CAT,RETIRED);
            exec(c,"""
                insert into school_asset_state_event(school_id,category_id,asset_id,id,operation_id,actor_subject,asset_revision,before_state,after_state,changed_on,changed_at)
                values (?,?,?,?,?,?,1,'AVAILABLE','OUT_OF_SERVICE',date '2025-01-02',cast('2025-01-02T01:00:00Z' as timestamptz)),
                       (?,?,?,?,?,?,1,'AVAILABLE','OUT_OF_SERVICE',date '2025-01-02',cast('2025-01-02T01:00:00Z' as timestamptz)),
                       (?,?,?,?,?,?,2,'OUT_OF_SERVICE','RETIRED',date '2025-01-03',cast('2025-01-03T01:00:00Z' as timestamptz))
                """,school,CAT,OUT,id(7),id(10),actor,school,CAT,RETIRED,id(8),id(11),actor,school,CAT,RETIRED,id(9),id(12),actor);
            c.commit();
        }
        return new Fixture(school,role,actor);
    }

    private static void lose(Connection c,Fixture f,String mode)throws Exception{
        switch(mode){
            case "grant","missing"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='inventory.assets.manage'",f.school(),f.role());
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());
            default->throw new AssertionError("Unexpected wait mode");
        }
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
        while(count(observer,"select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app' and cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected asset label wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1950000-0000-4000-8000-%012d".formatted(n));}
}
