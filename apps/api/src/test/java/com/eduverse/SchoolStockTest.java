package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolStockTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStockTest {
    private static final UUID SCHOOL=id(1), SECOND=id(2);
    private static final String ROOT="/api/v1/schools/"+SCHOOL+"/inventory/stock", ITEMS=ROOT+"/items";
    private static final String READ="stock-test-reader", MANAGE="stock-test-manager", PEER="stock-test-other-manager", OUTSIDE="stock-test-outside";
    private static final String TZ="Pacific/Kiritimati";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()){
            try(var rows=s.executeQuery("select (clock_timestamp() at time zone '"+TZ+"')::date")){
                assertThat(rows.next()).isTrue();
                today=rows.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(SCHOOL,SECOND)){
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic stock school','#164E63','%s','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-stock-cedar":"synthetic-stock-willow",TZ));
                grant(s,school,READ,"inventory.stock.read");
                grant(s,school,MANAGE,"inventory.stock.manage");
                grant(s,school,PEER,"inventory.stock.manage");
                s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+OUTSIDE+"')");
            }
        }
    }

    @Test
    void exactRolesAndAtomicImmutableQuantityLedger() throws Exception {
        mvc.perform(get(ITEMS)).andExpect(status().isUnauthorized());
        act(get(ITEMS),READ,null).andExpect(status().isForbidden());
        act(get(ROOT+"/capabilities"),MANAGE,null).andExpect(status().isForbidden());
        enable(SCHOOL);enable(SECOND);
        act(get(ROOT+"/capabilities"),OUTSIDE,null).andExpect(status().isForbidden());
        act(get(ROOT+"/capabilities"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canManage").value(false));
        act(get(ROOT+"/capabilities"),MANAGE,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canManage").value(true));
        act(get(ITEMS),MANAGE,null).andExpect(status().isForbidden());
        act(post(ITEMS),READ,newItem("LAB")).andExpect(status().isForbidden());
        act(post(ITEMS),MANAGE,newItem("INVALID/CODE")).andExpect(status().isBadRequest());
        String item=create(" lab.01 ");
        act(post(ITEMS),MANAGE,newItem("LAB.01")).andExpect(status().isConflict());
        String base=ITEMS+"/"+item, ledger=base+"/movements";
        act(get(base),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.code").value("LAB.01"))
            .andExpect(jsonPath("$.unitLabel").value("piece")).andExpect(jsonPath("$.quantity").value(0));
        act(get(base.replace(SCHOOL.toString(),SECOND.toString())),READ,null).andExpect(status().isNotFound());
        act(get(base),MANAGE,null).andExpect(status().isForbidden());
        act(get(ledger),MANAGE,null).andExpect(status().isForbidden());
        act(post(ledger),READ,movement("RECEIPT",1,0,UUID.randomUUID())).andExpect(status().isForbidden());
        act(post(ledger),MANAGE,movement("RECEIPT",0,0,UUID.randomUUID())).andExpect(status().isBadRequest());
        act(post(ledger),MANAGE,movement("RECEIPT",1_000_001,0,UUID.randomUUID())).andExpect(status().isBadRequest());
        act(post(ledger),MANAGE,movement("USED",1,0,UUID.randomUUID())).andExpect(status().isConflict());
        act(post(ledger),MANAGE,movement("RECEIPT",1,1,UUID.randomUUID())).andExpect(status().isConflict());

        UUID operation=UUID.randomUUID();
        String input=movement("RECEIPT",5,0,operation);
        String first=parse(act(post(ledger),MANAGE,input).andExpect(status().isCreated())
            .andExpect(jsonPath("$.itemRevision").value(1)).andExpect(jsonPath("$.previousQuantity").doesNotExist())
            .andExpect(jsonPath("$.resultingQuantity").doesNotExist())).get("id").asText();
        act(post(ledger),MANAGE,input).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first));
        act(post(ledger),PEER,input).andExpect(status().isConflict());
        act(post(ledger),MANAGE,movement("RECEIPT",4,0,operation)).andExpect(status().isConflict());
        act(post(ledger),MANAGE,movement("RECEIPT",5,1,operation)).andExpect(status().isConflict());
        act(put(base+"/retirement"),MANAGE,revision(1)).andExpect(status().isConflict());
        act(put(base+"/label"),MANAGE,"{\"label\":\" Renamed \","+
            "\"code\":\"CHANGED\",\"unitLabel\":\"Changed\",\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.quantity").doesNotExist());
        act(get(base),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.code").value("LAB.01"))
            .andExpect(jsonPath("$.unitLabel").value("piece")).andExpect(jsonPath("$.label").value("Renamed"));
        act(post(ledger),MANAGE,movement("USED",2,2,UUID.randomUUID())).andExpect(status().isCreated())
            .andExpect(jsonPath("$.itemRevision").value(3));
        act(post(ledger),MANAGE,movement("USED",3,3,UUID.randomUUID())).andExpect(status().isCreated())
            .andExpect(jsonPath("$.itemRevision").value(4));
        act(put(base+"/retirement"),MANAGE,revision(3)).andExpect(status().isConflict());
        act(put(base+"/retirement"),MANAGE,revision(4)).andExpect(status().isOk()).andExpect(jsonPath("$.active").value(false));
        act(post(ledger),MANAGE,movement("RECEIPT",2,5,UUID.randomUUID())).andExpect(status().isConflict());
        act(post(ledger),MANAGE,input).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first));
        var list=parse(act(get(ledger).param("limit","1"),READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$[0].itemRevision").value(1))
            .andExpect(jsonPath("$[0].previousQuantity").value(0)).andExpect(jsonPath("$[0].resultingQuantity").value(5))
            .andExpect(jsonPath("$[0].movedOn").value(today.toString())));
        assertThat(list.toString()).doesNotContain(READ,MANAGE,operation.toString(),"actorSubject","operationId");
        act(get(ledger).param("after","1"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].itemRevision").value(3))
            .andExpect(jsonPath("$[0].previousQuantity").value(5)).andExpect(jsonPath("$[0].resultingQuantity").value(3))
            .andExpect(jsonPath("$[1].previousQuantity").value(3)).andExpect(jsonPath("$[1].resultingQuantity").value(0));
        assertThat(count("select count(*) from audit_event where school_id='"+SCHOOL+"' and target_resource_id='"+item
            +"' and action='inventory.stock.moved'")).isEqualTo(3);

        String overflow=create("MAX-TEST");
        execute("update school_stock_item set quantity=1000000000 where school_id='"+SCHOOL+"' and id='"+overflow+"'");
        act(post(ITEMS+"/"+overflow+"/movements"),MANAGE,movement("RECEIPT",1,0,UUID.randomUUID())).andExpect(status().isConflict());
        act(get(ITEMS+"/"+overflow+"/movements"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));

        String concurrent=create("RACE-TEST");
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var a=pool.submit(()->concurrent(concurrent,ready,go));
            var b=pool.submit(()->concurrent(concurrent,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            assertThat(List.of(a.get(15,TimeUnit.SECONDS),b.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        act(get(ITEMS+"/"+concurrent),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.quantity").value(3)).andExpect(jsonPath("$.revision").value(1));
        act(get(ITEMS+"/"+concurrent+"/movements"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].resultingQuantity").value(3));
    }
    private int concurrent(String item,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic start barrier timed out");
        return act(post(ITEMS+"/"+item+"/movements"),MANAGE,movement("RECEIPT",3,0,UUID.randomUUID())).andReturn().getResponse().getStatus();
    }
    private String create(String code)throws Exception{
        return parse(act(post(ITEMS),MANAGE,newItem(code)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.quantity").doesNotExist())).get("id").asText();
    }
    private ResultActions act(MockHttpServletRequestBuilder method,String actor,String body)throws Exception{
        if(body!=null)method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String newItem(String code){return "{\"code\":\""+code+"\",\"label\":\"Synthetic item\",\"unitLabel\":\"piece\"}";}
    private static String revision(long revision){return "{\"expectedRevision\":"+revision+"}";}
    private static String movement(String dir,int amount,long revision,UUID op){
        return "{\"direction\":\""+dir+"\",\"amount\":"+amount+",\"expectedRevision\":"+revision+",\"operationId\":\""+op+"\"}";
    }
    private static UUID id(long suffix){return new UUID(0xa620000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery(sql)){if(!rows.next())throw new AssertionError("No count");return rows.getLong(1);}
    }
    private static void enable(UUID school)throws Exception{
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','inventory',true,1)");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
