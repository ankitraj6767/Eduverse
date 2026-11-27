package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolStockAlertsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStockAlertsTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2);
    private static final String STOCK="/api/v1/schools/"+CEDAR+"/inventory/stock";
    private static final String ITEMS=STOCK+"/items", ALERTS=STOCK+"/low-stock";
    private static final String READ="alerts-synth-reader", MANAGE="alerts-synth-manager";
    private static final String STOCK_READ="alerts-synth-stock-reader", STOCK_MANAGE="alerts-synth-stock-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var statement=c.createStatement()){
            for(UUID school:List.of(CEDAR,WILLOW)){
                statement.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic alert school','#164E63','Asia/Kolkata','en-IN',false)
                    """.formatted(school,school.equals(CEDAR)?"synthetic-alert-cedar":"synthetic-alert-willow"));
                grant(statement,school,READ,"inventory.stock.alerts.read");
                grant(statement,school,MANAGE,"inventory.stock.alerts.manage");
                grant(statement,school,STOCK_READ,"inventory.stock.read");
                grant(statement,school,STOCK_MANAGE,"inventory.stock.manage");
            }
        }
    }

    @Test
    void discreteAuthorizationStrictBoundsComputedQualificationAndSharedStockLock() throws Exception {
        mvc.perform(get(ALERTS)).andExpect(status().isUnauthorized());
        act(get(ALERTS+"/capabilities"),READ,null).andExpect(status().isForbidden());
        enable(CEDAR);enable(WILLOW);
        act(get(ALERTS+"/capabilities"),READ,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canManage").value(false))
            .andExpect(jsonPath("$.length()").value(2));
        act(get(ALERTS+"/capabilities"),MANAGE,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canManage").value(true));
        act(get(ALERTS+"/capabilities"),STOCK_READ,null).andExpect(status().isForbidden());
        act(get(ALERTS),STOCK_MANAGE,null).andExpect(status().isForbidden());
        act(get(ALERTS),MANAGE,null).andExpect(status().isForbidden());
        act(get(ALERTS).param("limit","0"),READ,null).andExpect(status().isBadRequest());
        act(get(ALERTS).param("limit","101"),READ,null).andExpect(status().isBadRequest());
        act(get(ALERTS).param("after","not-a-uuid"),READ,null).andExpect(status().isBadRequest());
        assertThat(current(ALERTS)).isEmpty();
        String item=create("PAPER.01");
        String base=ITEMS+"/"+item, config=config(item);
        assertThat(current(ALERTS)).isEmpty();
        act(get(config),MANAGE,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.itemId").value(item)).andExpect(jsonPath("$.threshold").value(nullValue()))
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.length()").value(3));
        act(get(config),READ,null).andExpect(status().isForbidden());
        act(put(config),STOCK_MANAGE,input("0",0)).andExpect(status().isForbidden());
        act(get(base),MANAGE,null).andExpect(status().isForbidden());
        act(post(base+"/movements"),MANAGE,movement("RECEIPT",1,0)).andExpect(status().isForbidden());
        act(get(other(config)),MANAGE,null).andExpect(status().isNotFound());
        act(put(other(config)),MANAGE,input("1",0)).andExpect(status().isNotFound());
        for(String invalid:List.of(
            "{}", "null", "[]", "{\"expectedRevision\":0}", "{\"threshold\":null}",
            "{\"threshold\":null,\"expectedRevision\":null}", "{\"threshold\":5,\"expectedRevision\":0.0}",
            "{\"threshold\":1,\"expectedRevision\":\"0\"}", "{\"threshold\":1,\"expectedRevision\":9007199254740991}",
            "{\"threshold\":null,\"threshold\":1,\"expectedRevision\":0}", "{\"threshold\":1,\"expectedRevision\":0,\"expectedRevision\":1}",
            "{\"threshold\":1,\"expectedRevision\":0,\"quantity\":100}",
            input("-1",0),input("1000000001",0),input("5.0",0),input("1e2",0),input("\"5\"",0),input("true",0))) {
            act(put(config),MANAGE,invalid).andExpect(status().isBadRequest());
        }
        act(put(config),MANAGE,input("null",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.threshold").value(nullValue()));
        assertThat(audits(item)).isZero();

        act(put(config),MANAGE,input("5",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.threshold").value(5));
        var alert=parse(act(get(ALERTS),READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))).get(0);
        assertThat(fields(alert)).containsExactlyInAnyOrder("itemId","code","label","unitLabel","quantity","threshold");
        assertThat(alert.get("itemId").asText()).isEqualTo(item);
        assertThat(alert.get("quantity").asInt()).isZero();
        assertThat(current(other(ALERTS))).isEmpty();
        act(get(base),STOCK_READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.threshold").doesNotExist()).andExpect(jsonPath("$.length()").value(7));
        act(put(config),MANAGE,input("5",0)).andExpect(status().isConflict());
        act(put(config),MANAGE,input("5",1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(item)).isEqualTo(1);
        act(post(base+"/movements"),STOCK_MANAGE,movement("RECEIPT",5,0)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.itemRevision").value(1)).andExpect(jsonPath("$.threshold").doesNotExist());
        act(get(ALERTS),READ,null).andExpect(jsonPath("$[0].quantity").value(5)).andExpect(jsonPath("$[0].threshold").value(5));
        act(post(base+"/movements"),STOCK_MANAGE,movement("RECEIPT",1,1)).andExpect(status().isCreated());
        assertThat(current(ALERTS)).isEmpty();
        act(post(base+"/movements"),STOCK_MANAGE,movement("USED",6,2)).andExpect(status().isCreated());
        assertThat(current(ALERTS)).containsExactly(item);
        act(put(config),MANAGE,input("null",1)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.threshold").value(nullValue()));
        assertThat(current(ALERTS)).isEmpty();
        act(put(config),MANAGE,input("0",0)).andExpect(status().isConflict());
        act(put(config),MANAGE,input("0",2)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(3));
        assertThat(current(ALERTS)).containsExactly(item);
        String another=create("TONER.01");
        act(put(config(another)),MANAGE,input("1000000000",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.threshold").value(1000000000));
        String first=parse(act(get(ALERTS).param("limit","1"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1))).get(0).get("itemId").asText();
        act(get(ALERTS).param("after",first),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].itemId").value(first.equals(item)?another:item));

        // Same configuration revision wins once even though the stock revision is unchanged.
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var a=pool.submit(()->raced(put(config),MANAGE,input("8",3),ready,go));
            var b=pool.submit(()->raced(put(config),MANAGE,input("9",3),ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            assertThat(List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        act(get(config),MANAGE,null).andExpect(jsonPath("$.revision").value(4));
        assertThat(audits(item)).isEqualTo(4);

        var bothReady=new CountDownLatch(2);var start=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var retirement=pool.submit(()->raced(put(base+"/retirement"),STOCK_MANAGE,"{\"expectedRevision\":3}",bothReady,start));
            var threshold=pool.submit(()->raced(put(config),MANAGE,input("7",4),bothReady,start));
            assertThat(bothReady.await(10,TimeUnit.SECONDS)).isTrue();start.countDown();
            assertThat(retirement.get(10,TimeUnit.SECONDS)).isEqualTo(200);
            assertThat(threshold.get(10,TimeUnit.SECONDS)).isIn(200,409);
        }
        assertThat(current(ALERTS)).containsExactly(another);
        act(put(config),MANAGE,input("3",4)).andExpect(status().isConflict());
        act(get(base),STOCK_READ,null).andExpect(jsonPath("$.active").value(false)).andExpect(jsonPath("$.revision").value(4));
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+MANAGE+"'");
        act(get(config),MANAGE,null).andExpect(status().isForbidden());
        act(put(config(another)),MANAGE,input("0",1)).andExpect(status().isForbidden());
    }

    private static List<String> fields(JsonNode node){
        var fields=new ArrayList<String>();node.fieldNames().forEachRemaining(fields::add);return fields;
    }
    private List<String> current(String path)throws Exception{
        var rows=parse(act(get(path),READ,null).andExpect(status().isOk()));
        var ids=new ArrayList<String>();for(var row:rows)ids.add(row.get("itemId").asText());return ids;
    }
    private String create(String code)throws Exception{
        return parse(act(post(ITEMS),STOCK_MANAGE,"{\"code\":\""+code+"\",\"label\":\"Synthetic item\",\"unitLabel\":\"piece\"}")
            .andExpect(status().isCreated())).get("id").asText();
    }
    private int raced(MockHttpServletRequestBuilder request,String actor,String payload,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic concurrency start timed out");
        return act(request,actor,payload).andReturn().getResponse().getStatus();
    }
    private static String config(String item){return ITEMS+"/"+item+"/low-stock-threshold";}
    private static String other(String url){return url.replace(CEDAR.toString(),WILLOW.toString());}
    private static String input(String threshold,long revision){return "{\"threshold\":"+threshold+",\"expectedRevision\":"+revision+"}";}
    private static String movement(String direction,int amount,long revision){
        return "{\"direction\":\""+direction+"\",\"amount\":"+amount+",\"expectedRevision\":"+revision+",\"operationId\":\""+UUID.randomUUID()+"\"}";
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor,String payload)throws Exception{
        if(payload!=null)request.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static UUID id(long suffix){return new UUID(0xa650000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static void enable(UUID school)throws Exception{
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','inventory',true,1)");
    }
    private static long audits(String item)throws Exception{
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery(
            "select count(*) from audit_event where school_id='"+CEDAR+"' and resource_id='"+item+"' and action='inventory.stock.alert_threshold_changed'")){
            if(!rows.next())throw new AssertionError("No count");return rows.getLong(1);
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
