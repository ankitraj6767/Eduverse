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
@Import(StockReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StockReadCurrentAuthorityTest {
    static final UUID FIRST=id(1),RETIRED=id(2),UNKNOWN=id(3),RECEIPT=id(4),USED=id(5);
    static final String READER="synthetic-stock-read-reader",PEER="synthetic-stock-read-peer",MANAGER="synthetic-stock-read-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic stock read identities");};}}
    record Fixture(UUID school,UUID role,String reader){
        String root(){return "/api/v1/schools/"+school+"/inventory/stock";}
        String items(){return root()+"/items";}
    }
    @Test void currentReadOnlyScopeExactRetiredHistoryAndPagingRemainUnchanged()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        list(f,READER,null,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(FIRST.toString()));
        list(f,READER,FIRST,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(RETIRED.toString()));
        var detail=detail(f,READER,RETIRED).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.active").value(false)).andExpect(jsonPath("$.quantity").value(0))
            .andExpect(jsonPath("$.revision").value(3)).andReturn().getResponse();
        var keys=new java.util.HashSet<String>();json.readTree(detail.getContentAsString()).fieldNames().forEachRemaining(keys::add);
        assertThat(keys).containsExactlyInAnyOrder("id","code","label","unitLabel","quantity","active","revision");
        lookup(f,READER,"  box.retired  ").andExpect(status().isOk()).andExpect(jsonPath("$.id").value(RETIRED.toString()));
        history(f,READER,RETIRED,0,1).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(RECEIPT.toString()))
            .andExpect(jsonPath("$[0].itemRevision").value(1)).andExpect(jsonPath("$[0].direction").value("RECEIPT"));
        var movement=history(f,READER,RETIRED,1,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(USED.toString())).andExpect(jsonPath("$[0].direction").value("USED"))
            .andExpect(jsonPath("$[0].previousQuantity").value(10)).andExpect(jsonPath("$[0].resultingQuantity").value(0))
            .andReturn().getResponse();
        var moveKeys=new java.util.HashSet<String>();json.readTree(movement.getContentAsString()).get(0).fieldNames().forEachRemaining(moveKeys::add);
        assertThat(moveKeys).containsExactlyInAnyOrder("id","itemRevision","direction","amount","previousQuantity","resultingQuantity","movedOn","movedAt");
        history(f,READER,RETIRED,2,1).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        detail(f,READER,UNKNOWN).andExpect(status().isNotFound());
        history(f,READER,UNKNOWN,0,10).andExpect(status().isNotFound());
        lookup(f,READER,"UNKNOWN").andExpect(status().isNotFound()).andExpect(content().string(""));
        for(String actor:List.of(MANAGER,PEER)){
            detail(f,actor,RETIRED).andExpect(status().isForbidden());
            list(f,actor,null,10).andExpect(status().isForbidden());
            lookup(f,actor,"BOX.RETIRED").andExpect(status().isForbidden());
            history(f,actor,RETIRED,0,10).andExpect(status().isForbidden());
        }
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }
    @Test void actualModuleItemAndHistoryRelationWaitRecheckRoleMembershipModuleBeforeResponse()throws Exception{
        for(String gate:List.of("key","list","detail","missingDetail","lookup","missingLookup","historyItem","historyLedger","missingHistory")){
            var f=fixture(READER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("key")){
                    marker="%module_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":inventory");
                }else if(gate.equals("historyItem")){
                    marker="%from school_stock_item%for share%";
                    exec(blocker,"select id from school_stock_item where school_id=? and id=? for update",f.school(),RETIRED);
                }else if(gate.equals("historyLedger")){
                    marker="%from school_stock_movement%";exec(blocker,"lock table school_stock_movement in access exclusive mode");
                }else{
                    marker="%from school_stock_item%";exec(blocker,"lock table school_stock_item in access exclusive mode");
                }
                var pending=pool.submit(()->switch(gate){
                    case "list"->list(f,READER,FIRST,1).andReturn().getResponse();
                    case "lookup","missingLookup"->lookup(f,READER,gate.equals("lookup")?"BOX.RETIRED":"UNKNOWN").andReturn().getResponse();
                    case "historyItem","historyLedger","missingHistory"->history(f,READER,gate.equals("missingHistory")?UNKNOWN:RETIRED,0,10).andReturn().getResponse();
                    default->detail(f,READER,gate.equals("missingDetail")?UNKNOWN:RETIRED).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "detail","historyItem"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                            case "list","historyLedger"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());
                            case "missingHistory"->exec(c,"update school set active=false where id=?",f.school());
                            default->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='inventory.stock.read'",f.school(),f.role());
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic retired box","BOX.RETIRED","previousQuantity","resultingQuantity");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }
    private ResultActions list(Fixture f,String actor,UUID after,int limit)throws Exception{
        var r=get(f.items()).queryParam("limit",Integer.toString(limit)).with(auth(actor));
        if(after!=null)r.queryParam("after",after.toString());return mvc.perform(r);
    }
    private ResultActions detail(Fixture f,String actor,UUID item)throws Exception{return mvc.perform(get(f.items()+"/"+item).with(auth(actor)));}
    private ResultActions lookup(Fixture f,String actor,String code)throws Exception{
        return mvc.perform(post(f.root()+"/code-lookup").contentType("application/json").content(json.writeValueAsString(java.util.Map.of("code",code))).with(auth(actor)));
    }
    private ResultActions history(Fixture f,String actor,UUID item,long after,int limit)throws Exception{
        return mvc.perform(get(f.items()+"/"+item+"/movements").queryParam("after",Long.toString(after)).queryParam("limit",Integer.toString(limit)).with(auth(actor)));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String reader)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),managerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic stock read','#164E63','UTC','en-IN',false)",school,"synth-stock-read-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'inventory',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,reader,school,MANAGER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reader'),(?,?,'Synthetic manager')",school,role,school,managerRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,reader,role,school,MANAGER,managerRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'inventory.stock.read'),(?,?,'inventory.stock.manage')",school,role,school,managerRole);
            exec(c,"insert into school_stock_item(school_id,id,code,label,unit_label,quantity,active,revision) values (?,?,'FIRST','Synthetic first box','box',0,true,0),(?,?,'BOX.RETIRED','Synthetic retired box','box',0,false,3)",school,FIRST,school,RETIRED);
            exec(c,"insert into school_stock_movement(school_id,item_id,id,operation_id,actor_subject,item_revision,direction,amount,previous_quantity,resulting_quantity,moved_on,moved_at) values (?,?,?,?,?,1,'RECEIPT',10,0,10,date '2025-01-01',cast('2025-01-01T01:00:00Z' as timestamptz)),(?,?,?,?,?,2,'USED',10,10,0,date '2025-01-02',cast('2025-01-02T01:00:00Z' as timestamptz))",school,RETIRED,RECEIPT,id(6),MANAGER,school,RETIRED,USED,id(7),MANAGER);
            c.commit();return new Fixture(school,role,reader);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("school_stock_item","school_stock_movement","school_stock_alert_threshold","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected stock read wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a17d0000-0000-4000-8000-%012d".formatted(n));}
}
