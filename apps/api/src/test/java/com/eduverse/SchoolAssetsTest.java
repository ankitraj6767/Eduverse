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
@Import(SchoolAssetsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolAssetsTest {
    private static final UUID SCHOOL=id(1), SECOND=id(2);
    private static final String ROOT="/api/v1/schools/"+SCHOOL+"/inventory/assets", CATEGORIES=ROOT+"/categories";
    private static final String READ="asset-test-reader", MANAGE="asset-test-manager", PEER="asset-test-peer-manager", STOCK="asset-test-stock-only";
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
                    values ('%s','%s','Synthetic asset school','#164E63','%s','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-asset-cedar":"synthetic-asset-willow",TZ));
                grant(s,school,READ,List.of("inventory.assets.read"));
                grant(s,school,MANAGE,List.of("inventory.assets.manage"));
                grant(s,school,PEER,List.of("inventory.assets.manage"));
                grant(s,school,STOCK,List.of("inventory.stock.read","inventory.stock.manage"));
            }
        }
    }

    @Test
    void exactImmutableFixedAssetLifecycleAndAtomicEvents() throws Exception {
        mvc.perform(get(CATEGORIES)).andExpect(status().isUnauthorized());
        act(get(CATEGORIES),READ,null).andExpect(status().isForbidden());
        act(post(ROOT+"/tag-lookup"),READ,lookupTag("ITEM.01")).andExpect(status().isForbidden());
        act(get(ROOT+"/capabilities"),MANAGE,null).andExpect(status().isForbidden());
        enable(SCHOOL);enable(SECOND);
        act(get(ROOT+"/capabilities"),STOCK,null).andExpect(status().isForbidden());
        act(get(ROOT+"/capabilities"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(true)).andExpect(jsonPath("$.canManage").value(false));
        act(get(ROOT+"/capabilities"),MANAGE,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canManage").value(true));
        act(get(CATEGORIES),MANAGE,null).andExpect(status().isForbidden());
        act(post(CATEGORIES),READ,category("EQUIP")).andExpect(status().isForbidden());
        String first=createdCategory(" equip ");
        String second=createdCategory("OTHER");
        act(post(CATEGORIES),MANAGE,category("EQUIP")).andExpect(status().isConflict());
        String items=CATEGORIES+"/"+first+"/items", otherItems=CATEGORIES+"/"+second+"/items";
        act(post(items),MANAGE,"{\"tag\":\"A1\",\"label\":\"Synthetic\",\"purchasePrice\":123}").andExpect(status().isBadRequest());
        act(post(items),MANAGE,"{\"tag\":123,\"label\":\"Synthetic\"}").andExpect(status().isBadRequest());
        String asset=register(items," item.01 ");
        act(post(otherItems),MANAGE,newAsset("ITEM.01")).andExpect(status().isConflict());
        String exact=items+"/"+asset, events=exact+"/state-events";
        exactReadOnlyTagLookup(first,asset,otherItems);
        act(get(exact),MANAGE,null).andExpect(status().isForbidden());
        act(get(events),MANAGE,null).andExpect(status().isForbidden());
        act(get(exact),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.tag").value("ITEM.01")).andExpect(jsonPath("$.state").value("AVAILABLE"))
            .andExpect(jsonPath("$.registeredOn").value(today.toString())).andExpect(jsonPath("$.categoryLabel").value("Original category"));
        act(get(exact.replace(first,second)),READ,null).andExpect(status().isNotFound());
        act(get(exact.replace(SCHOOL.toString(),SECOND.toString())),READ,null).andExpect(status().isNotFound());
        act(put(exact+"/label"),MANAGE,"{\"label\":\"Synthetic rename\",\"tag\":\"CHANGED\",\"expectedRevision\":0}")
            .andExpect(status().isBadRequest());
        act(put(exact+"/label"),MANAGE,"{\"label\":\"Synthetic rename\",\"expectedRevision\":0}").andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1)).andExpect(jsonPath("$.label").doesNotExist());
        act(get(exact),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.tag").value("ITEM.01"));
        act(post(events),READ,transition("OUT_OF_SERVICE",1,UUID.randomUUID())).andExpect(status().isForbidden());
        act(post(events),MANAGE,transition("RETIRED",1,UUID.randomUUID())).andExpect(status().isConflict());
        act(post(events),MANAGE,"{\"state\":1,\"expectedRevision\":1,\"operationId\":\""+UUID.randomUUID()+"\"}")
            .andExpect(status().isBadRequest());

        UUID key=UUID.randomUUID();
        String operation=transition("OUT_OF_SERVICE",1,key);
        var receipt=parse(act(post(events),MANAGE,operation).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.assetRevision").value(2)));
        assertThat(receipt.size()).isEqualTo(2);
        act(post(events),MANAGE,operation).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(receipt.get("id").asText()));
        act(post(events),PEER,operation).andExpect(status().isConflict());
        act(post(events),MANAGE,transition("RETIRED",1,key)).andExpect(status().isConflict());
        act(post(events),MANAGE,transition("OUT_OF_SERVICE",2,key)).andExpect(status().isConflict());
        act(put(CATEGORIES+"/"+first),MANAGE,"{\"label\":\"New category\",\"enabled\":false,\"expectedRevision\":0}")
            .andExpect(status().isOk());
        act(put(CATEGORIES+"/"+first),MANAGE,"{\"label\":\"Stale\",\"enabled\":true,\"expectedRevision\":0}")
            .andExpect(status().isConflict());
        act(post(items),MANAGE,newAsset("RETIRED-CAT")).andExpect(status().isNotFound());
        act(get(exact),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.categoryLabel").value("Original category"));
        act(post(events),MANAGE,transition("AVAILABLE",2,UUID.randomUUID())).andExpect(status().isCreated());
        act(post(events),MANAGE,transition("OUT_OF_SERVICE",3,UUID.randomUUID())).andExpect(status().isCreated());
        act(post(events),MANAGE,transition("RETIRED",4,UUID.randomUUID())).andExpect(status().isCreated());
        act(post(events),MANAGE,transition("AVAILABLE",5,UUID.randomUUID())).andExpect(status().isConflict());
        act(post(ROOT+"/tag-lookup"),READ,lookupTag("ITEM.01")).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("RETIRED"));
        act(put(exact+"/label"),MANAGE,"{\"label\":\"Retired rename\",\"expectedRevision\":5}").andExpect(status().isConflict());
        act(post(events),MANAGE,operation).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(receipt.get("id").asText()));
        // Corroborate the original receipt, not the newer current asset state:
        // revision 1 was a label edit, and three later state events already exist.
        var page=parse(act(get(events).param("after","1").param("limit","1"),READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(receipt.get("id").asText()))
            .andExpect(jsonPath("$[0].assetRevision").value(2)).andExpect(jsonPath("$[0].beforeState").value("AVAILABLE"))
            .andExpect(jsonPath("$[0].afterState").value("OUT_OF_SERVICE")).andExpect(jsonPath("$[0].changedOn").value(today.toString())));
        assertThat(page.toString()).doesNotContain(MANAGE,key.toString(),"operationId","actorSubject","purchasePrice");
        act(get(events).param("after","2"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$[2].beforeState").value("OUT_OF_SERVICE")).andExpect(jsonPath("$[2].afterState").value("RETIRED"));
        assertThat(count("select count(*) from audit_event where school_id='"+SCHOOL+"' and target_resource_id='"+asset
            +"' and action='inventory.assets.state_changed'")).isEqualTo(4);

        String competing=register(otherItems,"RACE");
        String racing=otherItems+"/"+competing+"/state-events";
        var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)){
            var a=pool.submit(()->race(racing,ready,go));
            var b=pool.submit(()->race(racing,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            assertThat(List.of(a.get(15,TimeUnit.SECONDS),b.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        act(get(racing),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        act(get(otherItems+"/"+competing),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("OUT_OF_SERVICE")).andExpect(jsonPath("$.revision").value(1));
    }
    @Test
    void actualLateAuditWaitThenCurrentGrantOrMembershipLossRollsBackAssetAndEvent()throws Exception{
        for(boolean membershipLoss:List.of(false,true)){
            UUID school=UUID.randomUUID(),category=UUID.randomUUID(),asset=UUID.randomUUID(),operation=UUID.randomUUID();
            try(var c=db();var st=c.createStatement()){
                st.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values ('"+school+"','synthetic-asset-wait-"+school+"','Synthetic asset wait school','#164E63','UTC','en-IN',false)");
                grant(st,school,MANAGE,List.of("inventory.assets.manage"));
                grant(st,school,READ,List.of("inventory.assets.read"));
                st.execute("insert into school_asset_category(school_id,id,code,label) values ('"+school+"','"+category+"','WAIT','Synthetic category')");
                st.execute("insert into school_asset(school_id,category_id,id,tag,label,category_label,registered_on) values ('"+school+"','"+category+"','"+asset+"','WAIT.01','Synthetic asset','Synthetic category',date '2032-01-01')");
            }
            enable(school);
            String exact="/api/v1/schools/"+school+"/inventory/assets/categories/"+category+"/items/"+asset;
            String events=exact+"/state-events",body=transition("OUT_OF_SERVICE",0,operation);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                try(var st=blocker.createStatement()){st.execute("lock table audit_event in access exclusive mode");}
                int pid;
                try(var st=blocker.createStatement();var rows=st.executeQuery("select pg_backend_pid()")){rows.next();pid=rows.getInt(1);}
                var pending=pool.submit(()->act(post(events),MANAGE,body).andReturn().getResponse().getStatus());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count("select count(*) from pg_stat_activity where "+pid+"=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike '%insert into audit_event%'")==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("No actual blocked asset audit INSERT");
                        Thread.sleep(25);
                    }
                    try(var c=db();var st=c.createStatement()){
                        if(membershipLoss)st.execute("update school_membership set active=false where school_id='"+school+"' and subject='"+MANAGE+"'");
                        else st.execute("delete from role_permission where school_id='"+school+"' and permission='inventory.assets.manage'");
                    }
                }finally{blocker.rollback();}
                assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(403);
            }
            act(get(exact),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("AVAILABLE"))
                .andExpect(jsonPath("$.revision").value(0)).andExpect(jsonPath("$.tag").value("WAIT.01"));
            act(get(events),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
            act(post(events),MANAGE,body).andExpect(status().isForbidden());
            assertThat(count("select count(*) from school_asset_state_event where school_id='"+school+"' and category_id='"+category+"' and asset_id='"+asset+"'")).isZero();
            assertThat(count("select count(*) from audit_event where school_id='"+school+"' and action='inventory.assets.state_changed'")).isZero();
        }
    }
    private void exactReadOnlyTagLookup(String categoryId,String asset,String otherItems)throws Exception {
        String route=ROOT+"/tag-lookup", foreign=route.replace(SCHOOL.toString(),SECOND.toString());
        register(otherItems,"ITEM.010");
        String foreignCategory=parse(act(post(CATEGORIES.replace(SCHOOL.toString(),SECOND.toString())),MANAGE,
            category("FOREIGNTAG")).andExpect(status().isCreated())).get("id").asText();
        String foreignItems=CATEGORIES.replace(SCHOOL.toString(),SECOND.toString())+"/"+foreignCategory+"/items";
        String foreignAsset=register(foreignItems,"ITEM.01");
        register(foreignItems,"FOREIGN.ONLY");
        long audits=count("select count(*) from audit_event where school_id in ('"+SCHOOL+"','"+SECOND+"')");
        mvc.perform(post(route).contentType(MediaType.APPLICATION_JSON).content(lookupTag("ITEM.01")))
            .andExpect(status().isUnauthorized());
        act(get(route),READ,null).andExpect(status().isMethodNotAllowed());
        mvc.perform(post(route).contentType(MediaType.TEXT_PLAIN).content("ITEM.01").with(jwt().jwt(j->j.subject(READ))))
            .andExpect(status().isUnsupportedMediaType());
        act(post(route),MANAGE,lookupTag("ITEM.01")).andExpect(status().isForbidden());
        act(post(route),STOCK,lookupTag("ITEM.01")).andExpect(status().isForbidden());
        var own=parse(act(post(route),READ,lookupTag(" item.01 ")).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.id").value(asset)).andExpect(jsonPath("$.categoryId").value(categoryId))
            .andExpect(jsonPath("$.state").value("AVAILABLE")));
        assertThat(own.size()).isEqualTo(3);
        act(post(foreign),READ,lookupTag("ITEM.01")).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(foreignAsset)).andExpect(jsonPath("$.categoryId").value(foreignCategory));
        for(String missing:List.of("ITEM.0","FOREIGN.ONLY","UNKNOWN")) {
            act(post(route),READ,lookupTag(missing)).andExpect(status().isNotFound())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        }
        for(String bad:List.of("{}", "{\"tag\":null}", "{\"tag\":5}", "{\"tag\":\"a\"}{}",
                "{\"tag\":\"a\",\"tag\":\"b\"}", "{\"tag\":\"a\",\"asset\":\"b\"}", "{\"tag\":\"https://example.test\"}")) {
            act(post(route),READ,bad).andExpect(status().isBadRequest());
        }
        assertThat(count("select count(*) from audit_event where school_id in ('"+SCHOOL+"','"+SECOND+"')")).isEqualTo(audits);
    }
    private static String lookupTag(String tag){return "{\"tag\":\""+tag+"\"}";}
    private int race(String path,CountDownLatch ready,CountDownLatch go)throws Exception{
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic coordination timed out");
        return act(post(path),MANAGE,transition("OUT_OF_SERVICE",0,UUID.randomUUID())).andReturn().getResponse().getStatus();
    }
    private String createdCategory(String code)throws Exception{
        return parse(act(post(CATEGORIES),MANAGE,category(code)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.label").doesNotExist())).get("id").asText();
    }
    private String register(String path,String tag)throws Exception{
        return parse(act(post(path),MANAGE,newAsset(tag)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.state").doesNotExist())).get("id").asText();
    }
    private ResultActions act(MockHttpServletRequestBuilder method,String actor,String body)throws Exception{
        if(body!=null)method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String category(String code){return "{\"code\":\""+code+"\",\"label\":\"Original category\"}";}
    private static String newAsset(String tag){return "{\"tag\":\""+tag+"\",\"label\":\"Synthetic fixed asset\"}";}
    private static String transition(String state,long revision,UUID op){
        return "{\"state\":\""+state+"\",\"expectedRevision\":"+revision+",\"operationId\":\""+op+"\"}";
    }
    private static UUID id(long suffix){return new UUID(0xa640000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(String sql)throws Exception{
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery(sql)){if(!rows.next())throw new AssertionError("No count");return rows.getLong(1);}
    }
    private static void enable(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement()){
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','inventory',true,1)");
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,List<String> permissions)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String permission:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
