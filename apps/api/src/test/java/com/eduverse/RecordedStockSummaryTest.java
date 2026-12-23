package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigDecimal;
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
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(RecordedStockSummaryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class RecordedStockSummaryTest{
    private static final UUID ITEM=id(1),SIBLING=id(2),EMPTY=id(3);
    private static final String READER="synthetic-stock-summary-reader",PEER="synthetic-stock-summary-peer",
        MANAGER="synthetic-stock-summary-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic stock summary");};}}
    record Fixture(UUID school,UUID role,String actor,LocalDate day){
        String path(UUID item){return "/api/v1/schools/"+school+"/inventory/stock/items/"+item+"/movement-summary";}
        LocalDate from(){return day.minusDays(3);}
        LocalDate to(){return day.minusDays(1);}
    }
    @Test void exactHistoricalStoredDateUnitAndRetiredItemScopeWithoutCurrentStockOrActors()throws Exception{
        var f=fixture(READER,false);var peer=fixture(PEER,true);
        var result=json.readTree(read(f.path(ITEM),READER,f.from(),f.to()).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.itemId").value(ITEM.toString()))
            .andExpect(jsonPath("$.unitLabel").value("piece")).andExpect(jsonPath("$.from").value(f.from().toString()))
            .andExpect(jsonPath("$.to").value(f.to().toString())).andExpect(jsonPath("$.days.length()").value(2))
            .andExpect(jsonPath("$.days[0].day").value(f.from().toString()))
            .andExpect(jsonPath("$.days[0].receiptCount").value(2)).andExpect(jsonPath("$.days[0].receivedQuantity").value(9))
            .andExpect(jsonPath("$.days[0].usedCount").value(1)).andExpect(jsonPath("$.days[0].usedQuantity").value(4))
            .andExpect(jsonPath("$.days[1].day").value(f.to().toString()))
            .andExpect(jsonPath("$.days[1].receiptCount").value(0)).andExpect(jsonPath("$.days[1].receivedQuantity").value(0))
            .andExpect(jsonPath("$.days[1].usedCount").value(1)).andExpect(jsonPath("$.days[1].usedQuantity").value(5))
            .andReturn().getResponse().getContentAsString());
        assertThat(result.size()).isEqualTo(6);
        for(var day:result.path("days"))assertThat(day.size()).isEqualTo(5);
        assertThat(result.toString()).doesNotContain(READER,MANAGER,"actorSubject","operationId","previousQuantity",
            "resultingQuantity","currentQuantity","quantityOnHand","opening","closing","revision","label");
        read(f.path(ITEM),MANAGER,f.from(),f.to()).andExpect(status().isForbidden());
        read(peer.path(ITEM),READER,peer.from(),peer.to()).andExpect(status().isForbidden());
        read(peer.path(ITEM),PEER,peer.from(),peer.to()).andExpect(status().isOk())
            .andExpect(jsonPath("$.unitLabel").value("box")).andExpect(jsonPath("$.days.length()").value(1))
            .andExpect(jsonPath("$.days[0].receivedQuantity").value(99));
        read(f.path(SIBLING),READER,f.from(),f.to()).andExpect(status().isOk())
            .andExpect(jsonPath("$.days[0].receivedQuantity").value(77));
        read(f.path(EMPTY),READER,f.from(),f.to()).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        read(f.path(ITEM),READER,f.from().plusDays(1),f.from().plusDays(1)).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        read(f.path(UUID.randomUUID()),READER,f.from(),f.to()).andExpect(status().isNotFound());
        try(var c=db()){exec(c,"update school_module_setting set enabled=false where school_id=? and module_key='inventory'",f.school());}
        read(f.path(ITEM),READER,f.from(),f.to()).andExpect(status().isForbidden());
        read(peer.path(ITEM),PEER,peer.from(),peer.to()).andExpect(status().isOk());
        assertUnchanged(f,false);assertUnchanged(peer,true);
    }
    @Test void strictHistoricalSchoolLocalDateAndQueryBoundsAndExactIntegerProjection()throws Exception{
        var f=fixture(READER,false);
        mvc.perform(get(f.path(ITEM)).param("from",f.from().toString()).param("to",f.to().toString())).andExpect(status().isUnauthorized());
        read(f.path(ITEM),READER,f.day().minusDays(31),f.to()).andExpect(status().isOk());
        read(f.path(ITEM),READER,f.day().minusDays(32),f.to()).andExpect(status().isBadRequest());
        read(f.path(ITEM),READER,f.to(),f.from()).andExpect(status().isBadRequest());
        read(f.path(ITEM),READER,f.to(),f.day()).andExpect(status().isBadRequest());
        read(f.path(ITEM),READER,f.day(),f.day()).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(ITEM)).param("from",f.from().toString(),f.from().toString()).param("to",f.to().toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(ITEM)).param("from",f.from().toString()).param("to",f.to().toString()).param("item","wrong")
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(ITEM)).param("from","0000-01-01").param("to",f.to().toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        assertThat(RecordedStockSummaryService.exact(new BigDecimal("9007199254740991"))).isEqualTo(9007199254740991L);
        for(String value:List.of("9007199254740992","999999999999999999999999","1.1","-1"))
            assertThatThrownBy(()->RecordedStockSummaryService.exact(new BigDecimal(value)))
                .isInstanceOf(ResponseStatusException.class).hasMessageContaining("422");
        assertUnchanged(f,false);
    }
    @Test void actualAggregateReadWaitThenCurrentRoleOrMembershipLossDeniesWithoutWriting()throws Exception{
        for(boolean revokeRole:List.of(true,false)){
            var f=fixture(READER,false);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table school_stock_movement in access exclusive mode");
                var pending=pool.submit(()->read(f.path(ITEM),READER,f.from(),f.to()).andReturn().getResponse());
                try{
                    await(blocker,"from school_stock_movement");
                    try(var c=db()){
                        if(revokeRole)exec(c,"delete from role_permission where school_id=? and role_id=? and permission='inventory.stock.read'",f.school(),f.role());
                        else exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                assertThat(response.getContentAsString()).doesNotContain("piece","receivedQuantity","usedQuantity","receiptCount",MANAGER);
            }
            assertUnchanged(f,false);
        }
    }
    private ResultActions read(String path,String actor,LocalDate from,LocalDate to)throws Exception{
        return mvc.perform(get(path).param("from",from.toString()).param("to",to.toString()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,boolean peer)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic stock report','#164E63','Pacific/Kiritimati','en-IN',false)",school,"synthetic-stock-summary-"+school);
            LocalDate day;
            try(var statement=c.createStatement();var rows=statement.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                rows.next();day=rows.getObject(1,LocalDate.class);
            }
            UUID role=grant(c,school,actor,"inventory.stock.read");grant(c,school,MANAGER,"inventory.stock.manage");
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'inventory',true,1)",school);
            item(c,school,ITEM,"ITEM",peer?"box":"piece",peer?99:0,peer,peer?1:6);
            item(c,school,SIBLING,"SIBLING","piece",78,true,2);
            item(c,school,EMPTY,"EMPTY","piece",0,true,0);
            if(peer)move(c,school,ITEM,1,"RECEIPT",99,0,99,day.minusDays(3));
            else{
                move(c,school,ITEM,1,"RECEIPT",6,0,6,day.minusDays(3));
                move(c,school,ITEM,2,"RECEIPT",3,6,9,day.minusDays(3));
                move(c,school,ITEM,3,"USED",4,9,5,day.minusDays(3));
                move(c,school,ITEM,4,"USED",5,5,0,day.minusDays(1));
                // Item revision 5 represents a later native label change, then retirement at 6.
            }
            move(c,school,SIBLING,1,"RECEIPT",77,0,77,day.minusDays(3));
            move(c,school,SIBLING,2,"RECEIPT",1,77,78,day);
            c.commit();return new Fixture(school,role,actor,day);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static void item(Connection c,UUID school,UUID id,String code,String unit,int quantity,boolean active,long revision)throws Exception{
        exec(c,"insert into school_stock_item(school_id,id,code,label,unit_label,quantity,active,revision) values (?,?,?,'Synthetic item',?,?,?,?)",
            school,id,code,unit,quantity,active,revision);
    }
    private static void move(Connection c,UUID school,UUID item,int revision,String direction,int amount,int before,int after,LocalDate day)throws Exception{
        // Historical dates are exactly the immutable stored local labels. The
        // corresponding UTC instant falls on the prior UTC date.
        exec(c,"insert into school_stock_movement(school_id,item_id,id,operation_id,actor_subject,item_revision,direction,amount,previous_quantity,resulting_quantity,moved_on,moved_at) values (?,?,?,?,?,?,?,?,?,?,?,cast(? as date)::timestamp at time zone 'Pacific/Kiritimati')",
            school,item,UUID.randomUUID(),UUID.randomUUID(),MANAGER,revision,direction,amount,before,after,day,day);
    }
    private static void assertUnchanged(Fixture f,boolean peer)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_stock_movement where school_id=?",f.school())).isEqualTo(peer?3:6);
            assertThat(count(c,"select count(*) from school_stock_item where school_id=?",f.school())).isEqualTo(3);
            assertThat(count(c,"select count(*) from school_stock_item where school_id=? and id=? and quantity=? and active=? and revision=?",f.school(),ITEM,peer?99:0,peer,peer?1:6)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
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
    private static UUID id(int n){return UUID.fromString("a1440000-0000-4000-8000-%012d".formatted(n));}
}
