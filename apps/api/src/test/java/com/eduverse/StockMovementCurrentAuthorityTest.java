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
@Import(StockMovementCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StockMovementCurrentAuthorityTest {
    static final UUID ITEM=id(1),OTHER=id(2),OP=id(3),CONSUME=id(4),UNKNOWN=id(5);
    static final String MANAGER="synthetic-stock-move-manager",PEER="synthetic-stock-move-peer",
        OTHER_MANAGER="synthetic-stock-move-other-manager",READER="synthetic-stock-move-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic stock movement identities");};}}
    record Fixture(UUID school,UUID role,String manager){
        String item(UUID item){return "/api/v1/schools/"+school+"/inventory/stock/items/"+item;}
        String path(UUID item){return item(item)+"/movements";}
    }

    @Test void sameActorExactHistoricalObservationAndLegacyReplayDoNotReapplyAfterRetirement()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var initial=stored(f);var peerBefore=stored(peer);
        observe(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isNotFound()).andExpect(content().string(""));
        assertThat(stored(f)).isEqualTo(initial);
        var first=move(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.itemRevision").value(1)).andReturn().getResponse();
        var firstJson=json.readTree(first.getContentAsString());UUID movement=UUID.fromString(firstJson.path("id").asText());
        var fields=new java.util.HashSet<String>();firstJson.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","itemRevision");
        var created=stored(f);
        var observed=observe(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse();
        assertThat(json.readTree(observed.getContentAsString())).isEqualTo(firstJson);
        for(var mismatch:List.of(
            observe(f,MANAGER,ITEM,"USED",10,0,OP),observe(f,MANAGER,ITEM,"RECEIPT",11,0,OP),
            observe(f,MANAGER,ITEM,"RECEIPT",10,1,OP),observe(f,MANAGER,OTHER,"RECEIPT",10,0,OP),
            observe(f,OTHER_MANAGER,ITEM,"RECEIPT",10,0,OP),observe(f,MANAGER,UNKNOWN,"RECEIPT",10,0,OP))){
            mismatch.andExpect(status().isNotFound()).andExpect(content().string(""));
        }
        observe(f,READER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isForbidden()).andExpect(content().string(""));
        observe(peer,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isForbidden()).andExpect(content().string(""));
        move(f,OTHER_MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isConflict());
        move(f,MANAGER,ITEM,"RECEIPT",11,0,OP).andExpect(status().isConflict());
        assertThat(stored(f)).isEqualTo(created);assertThat(stored(peer)).isEqualTo(peerBefore);
        move(f,MANAGER,ITEM,"USED",11,1,CONSUME).andExpect(status().isConflict());
        move(f,MANAGER,ITEM,"USED",10,1,CONSUME).andExpect(status().isCreated()).andExpect(jsonPath("$.itemRevision").value(2));
        mvc.perform(put(f.item(ITEM)+"/retirement").with(auth(MANAGER)).contentType("application/json").content("{\"expectedRevision\":2}"))
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        var retired=stored(f);
        observe(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(movement.toString()))
            .andExpect(jsonPath("$.itemRevision").value(1));
        move(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(movement.toString()));
        assertThat(stored(f)).isEqualTo(retired);
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_stock_item where school_id=? and id=? and quantity=0 and not active and revision=3",f.school(),ITEM)).isOne();
            assertThat(count(c,"select count(*) from school_stock_movement where school_id=? and item_id=?",f.school(),ITEM)).isEqualTo(2);
            assertThat(count(c,"select count(*) from school_stock_movement where school_id=? and item_id=? and id=? and previous_quantity=0 and resulting_quantity=10 and moved_on=(moved_at at time zone 'Pacific/Kiritimati')::date",f.school(),ITEM,movement)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='inventory.stock.moved'",f.school())).isEqualTo(2);
        }
    }

    @Test void exactClosedObservationIntentAndNoNewItemOrReceiptWrites()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        String path=f.path(ITEM)+"/recorded-observation",valid=input("RECEIPT",10,0,OP);
        for(String bad:List.of(valid.substring(0,valid.length()-1)+",\"direction\":\"RECEIPT\"}",
            valid.substring(0,valid.length()-1)+",\"extra\":true}",valid+" {}",
            input("receipt",10,0,OP),input("RECEIPT",0,0,OP),input("RECEIPT",1_000_001,0,OP),
            input("RECEIPT",10,-1,OP),input("RECEIPT",10,9_007_199_254_740_991L,OP),
            "{\"direction\":\"RECEIPT\",\"amount\":10,\"expectedRevision\":-0,\"operationId\":\""+OP+"\"}",
            "{\"direction\":\"RECEIPT\",\"amount\":1e1,\"expectedRevision\":0,\"operationId\":\""+OP+"\"}")){
            mvc.perform(post(path).with(auth(MANAGER)).contentType("application/json").content(bad)).andExpect(status().isBadRequest());
        }
        mvc.perform(post(path).queryParam("operation","ignored").with(auth(MANAGER)).contentType("application/json").content(valid)).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void actualModuleItemAndLedgerWaitDenyCurrentLossForNewReplayAndObservation()throws Exception{
        for(String gate:List.of("key","item","newReplayLookup","replay","mismatchedReplay","observe","observeAbsent")){
            var f=fixture(MANAGER);
            if(List.of("replay","mismatchedReplay","observe").contains(gate))
                move(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andExpect(status().isCreated());
            var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                String marker;
                if(gate.equals("key")){
                    marker="%module_lock%";exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:school-module:"+f.school()+":inventory");
                }else if(gate.equals("item")){
                    marker="%from school_stock_item%for update%";exec(blocker,"select id from school_stock_item where school_id=? and id=? for update",f.school(),ITEM);
                }else{
                    marker="%from school_stock_movement%";exec(blocker,"lock table school_stock_movement in access exclusive mode");
                }
                var pending=pool.submit(()->(gate.startsWith("observe")?observe(f,MANAGER,ITEM,"RECEIPT",10,0,OP):
                    move(f,MANAGER,ITEM,"RECEIPT",gate.equals("mismatchedReplay")?11:10,0,OP)).andReturn().getResponse());
                try{
                    await(observer,pid,marker,pending);
                    try(var c=db()){
                        switch(gate){
                            case "item","observe"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "mismatchedReplay","newReplayLookup"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(gate).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("itemRevision","resultingQuantity");
                if(gate.startsWith("observe"))assertThat(denied.getContentAsString()).isEmpty();
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    @Test void actualAuditWaitAfterBalanceAndLedgerDmlRollsBackAllOnLateCurrentLoss()throws Exception{
        for(String loss:List.of("role","membership","module","school")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->move(f,MANAGER,ITEM,"RECEIPT",10,0,OP).andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(loss){
                            case "membership"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),MANAGER);
                            case "module"->exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());
                            case "school"->exec(c,"update school set active=false where id=?",f.school());
                            default->revoke(c,f);
                        }
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(loss).isEqualTo(403);
                assertThat(denied.getContentAsString()).doesNotContain("itemRevision","resultingQuantity");
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions move(Fixture f,String actor,UUID item,String direction,int amount,long rev,UUID op)throws Exception{
        return mvc.perform(post(f.path(item)).with(auth(actor)).contentType("application/json").content(input(direction,amount,rev,op)));
    }
    private ResultActions observe(Fixture f,String actor,UUID item,String direction,int amount,long rev,UUID op)throws Exception{
        return mvc.perform(post(f.path(item)+"/recorded-observation").with(auth(actor)).contentType("application/json").content(input(direction,amount,rev,op)));
    }
    private String input(String direction,int amount,long rev,UUID op)throws Exception{
        return json.writeValueAsString(Map.of("direction",direction,"amount",amount,"expectedRevision",rev,"operationId",op));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static void revoke(Connection c,Fixture f)throws Exception{
        exec(c,"delete from role_permission where school_id=? and role_id=? and permission='inventory.stock.manage'",f.school(),f.role());
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID(),otherRole=UUID.randomUUID(),readerRole=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic stock movement','#164E63','Pacific/Kiritimati','en-IN',false)",school,"synth-stock-move-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'inventory',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,OTHER_MANAGER,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic other manager'),(?,?,'Synthetic reader')",school,role,school,otherRole,school,readerRole);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,role,school,OTHER_MANAGER,otherRole,school,READER,readerRole);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'inventory.stock.manage'),(?,?,'inventory.stock.manage'),(?,?,'inventory.stock.read')",school,role,school,otherRole,school,readerRole);
            exec(c,"insert into school_stock_item(school_id,id,code,label,unit_label) values (?,?,'ITEM','Synthetic item','box'),(?,?,'OTHER','Synthetic other item','box')",school,ITEM,school,OTHER);
            c.commit();return new Fixture(school,role,manager);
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected stock movement wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a17e0000-0000-4000-8000-%012d".formatted(n));}
}
