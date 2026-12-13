package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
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
import static org.hamcrest.Matchers.containsString;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolStockTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStockTest {
    private static final UUID SCHOOL=id(1), SECOND=id(2), LOOKUP_SCHOOL=id(3), LOOKUP_OTHER=id(4);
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
            var slugs=Map.of(SCHOOL,"synthetic-stock-cedar",SECOND,"synthetic-stock-willow",
                LOOKUP_SCHOOL,"synthetic-stock-lookup-cedar",LOOKUP_OTHER,"synthetic-stock-lookup-willow");
            for(var entry:slugs.entrySet()){
                UUID school=entry.getKey();
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic stock school','#164E63','%s','en-IN',false)
                    """.formatted(school,entry.getValue(),TZ));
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
    @Test
    void exactStockCodeLookupKeepsInventoryPrivateAndUnchanged() throws Exception {
        String firstRoot=ROOT.replace(SCHOOL.toString(),LOOKUP_SCHOOL.toString());
        String secondRoot=ROOT.replace(SCHOOL.toString(),LOOKUP_OTHER.toString());
        String route=firstRoot+"/code-lookup", other=secondRoot+"/code-lookup";
        String code="STORE-12_A.1", body=lookupCode(code);

        act(post(route),READ,body).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control",containsString("no-store")));
        enable(LOOKUP_SCHOOL);enable(LOOKUP_OTHER);
        String first=createAt(firstRoot+"/items"," store-12_a.1 ");
        String second=createAt(secondRoot+"/items",code);
        String retired=createAt(firstRoot+"/items","RETIRED.1");
        createAt(secondRoot+"/items","FOREIGN.ONLY");
        createAt(firstRoot+"/items","STORE-12_A.10");
        act(put(firstRoot+"/items/"+retired+"/retirement"),MANAGE,revision(0)).andExpect(status().isOk());
        act(post(firstRoot+"/items/"+first+"/movements"),MANAGE,movement("RECEIPT",7,0,UUID.randomUUID()))
            .andExpect(status().isCreated());

        String tenants=" where school_id in ('"+LOOKUP_SCHOOL+"','"+LOOKUP_OTHER+"')";
        long audits=count("select count(*) from audit_event"+tenants);
        long movements=count("select count(*) from school_stock_movement"+tenants);
        long items=count("select count(*) from school_stock_item"+tenants);
        mvc.perform(post(route).contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isUnauthorized())
            .andExpect(header().string("Cache-Control",containsString("no-store")));
        act(get(route),READ,null).andExpect(status().isMethodNotAllowed());
        mvc.perform(post(route).contentType(MediaType.TEXT_PLAIN).content(code).with(jwt().jwt(j->j.subject(READ))))
            .andExpect(status().isUnsupportedMediaType());
        for(String actor:List.of(MANAGE,OUTSIDE,"synthetic-stock-unlinked")) {
            for(String input:List.of(body,lookupCode("UNKNOWN"))) {
                JsonNode denied=parse(act(post(route),actor,input).andExpect(status().isForbidden())
                    .andExpect(header().string("Cache-Control",containsString("no-store")))
                    .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON)));
                assertThat(denied).isEqualTo(json.valueToTree(Map.of(
                    "type","about:blank","title","Forbidden","status",403,"instance",route)));
            }
        }

        var own=parse(act(post(route),READ,lookupCode("\tstore-12_a.1 "))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.id").value(first)).andExpect(jsonPath("$.code").value(code))
            .andExpect(jsonPath("$.label").value("Synthetic item")).andExpect(jsonPath("$.unitLabel").value("piece"))
            .andExpect(jsonPath("$.quantity").value(7)).andExpect(jsonPath("$.active").value(true))
            .andExpect(jsonPath("$.revision").value(1)));
        assertThat(own.size()).isEqualTo(7);
        act(post(other),READ,body).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(second)).andExpect(jsonPath("$.quantity").value(0));
        act(post(route),READ,lookupCode("retired.1")).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(retired)).andExpect(jsonPath("$.active").value(false))
            .andExpect(jsonPath("$.quantity").value(0)).andExpect(jsonPath("$.revision").value(1));
        for(String missing:List.of("STORE-12_A","FOREIGN.ONLY","UNKNOWN")) {
            act(post(route),READ,lookupCode(missing)).andExpect(status().isNotFound())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        }
        for(String bad:List.of("", "{}", "null", "[]", "{\"code\":null}", "{\"code\":5}", "{\"code\":[\"A\"]}",
            "{\"code\":\"a\"}{}", "{\"code\":\"a\",\"code\":\"b\"}", "{\"code\":\"a\",\"item\":\"b\"}",
            lookupCode("A".repeat(41)),lookupCode(" "),lookupCode(".START"),lookupCode("A/B"),lookupCode("A B"),
            lookupCode("Aé"),lookupCode("A\u0000B"))) {
            act(post(route),READ,bad).andExpect(status().isBadRequest())
                .andExpect(header().string("Cache-Control",containsString("no-store")));
        }
        String firstRole="select id from school_role where school_id='"+LOOKUP_SCHOOL+"' and label='"+READ+"'";
        execute("delete from role_permission where school_id='"+LOOKUP_SCHOOL+"' and permission='inventory.stock.read' and role_id=("
            +firstRole+")");
        act(post(route),READ,body).andExpect(status().isForbidden());
        act(post(other),READ,body).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(second));
        execute("insert into role_permission(school_id,role_id,permission) select '"+LOOKUP_SCHOOL+"',id,'inventory.stock.read' "
            +"from school_role where id=("+firstRole+") and school_id='"+LOOKUP_SCHOOL+"'");
        execute("update school_membership set active=false where school_id='"+LOOKUP_SCHOOL+"' and subject='"+READ+"'");
        act(post(route),READ,body).andExpect(status().isForbidden());
        execute("update school_membership set active=true where school_id='"+LOOKUP_SCHOOL+"' and subject='"+READ+"'");
        execute("update school_module_setting set enabled=false where school_id='"+LOOKUP_SCHOOL+"' and module_key='inventory'");
        act(post(route),READ,body).andExpect(status().isForbidden());
        act(post(other),READ,body).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(second));
        execute("update school_module_setting set enabled=true where school_id='"+LOOKUP_SCHOOL+"' and module_key='inventory'");
        act(post(route),READ,body).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first))
            .andExpect(jsonPath("$.quantity").value(7)).andExpect(jsonPath("$.revision").value(1));
        assertThat(count("select count(*) from audit_event"+tenants)).isEqualTo(audits);
        assertThat(count("select count(*) from school_stock_movement"+tenants)).isEqualTo(movements);
        assertThat(count("select count(*) from school_stock_item"+tenants)).isEqualTo(items);

        // Only after the untouched lookup assertions: record received units for the exact reviewed item.
        String selected=own.path("id").asText();
        long reviewed=own.path("revision").asLong(-1);
        String selectedLedger=firstRoot+"/items/"+selected+"/movements";
        UUID operation=UUID.randomUUID();
        String receiptInput=movement("RECEIPT",2,reviewed,operation);
        act(post(selectedLedger),READ,receiptInput).andExpect(status().isForbidden());
        var receipt=parse(act(post(selectedLedger),MANAGE,receiptInput).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.itemRevision").value(2))
            .andExpect(jsonPath("$.previousQuantity").doesNotExist()).andExpect(jsonPath("$.resultingQuantity").doesNotExist()));
        assertThat(receipt.size()).isEqualTo(2);
        String movementId=receipt.path("id").asText();
        act(post(selectedLedger),MANAGE,receiptInput).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.id").value(movementId))
            .andExpect(jsonPath("$.itemRevision").value(2));
        act(post(selectedLedger),MANAGE,movement("RECEIPT",2,reviewed,UUID.randomUUID())).andExpect(status().isConflict());

        act(get(selectedLedger).param("after",Long.toString(reviewed)).param("limit","1"),MANAGE,null)
            .andExpect(status().isForbidden());
        var matched=parse(act(get(selectedLedger).param("after",Long.toString(reviewed)).param("limit","1"),READ,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(movementId))
            .andExpect(jsonPath("$[0].itemRevision").value(2)).andExpect(jsonPath("$[0].direction").value("RECEIPT"))
            .andExpect(jsonPath("$[0].amount").value(2)).andExpect(jsonPath("$[0].previousQuantity").value(7))
            .andExpect(jsonPath("$[0].resultingQuantity").value(9)));
        assertThat(matched.toString()).doesNotContain(READ,MANAGE,operation.toString(),"actorSubject","operationId");
        act(post(route),READ,body).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(selected))
            .andExpect(jsonPath("$.quantity").value(9)).andExpect(jsonPath("$.revision").value(2));
        act(post(other),READ,body).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(second))
            .andExpect(jsonPath("$.quantity").value(0)).andExpect(jsonPath("$.revision").value(0));
        assertThat(count("select count(*) from school_stock_movement"+tenants)).isEqualTo(movements+1);
        assertThat(count("select count(*) from audit_event"+tenants)).isEqualTo(audits+1);
        assertThat(count("select count(*) from school_stock_item"+tenants)).isEqualTo(items);
    }
    private String lookupCode(String code)throws Exception {return json.writeValueAsString(Map.of("code",code));}
    private int concurrent(String item,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic start barrier timed out");
        return act(post(ITEMS+"/"+item+"/movements"),MANAGE,movement("RECEIPT",3,0,UUID.randomUUID())).andReturn().getResponse().getStatus();
    }
    private String create(String code)throws Exception{
        return createAt(ITEMS,code);
    }
    private String createAt(String items,String code)throws Exception{
        return parse(act(post(items),MANAGE,newItem(code)).andExpect(status().isCreated())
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
