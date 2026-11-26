package com.eduverse;

import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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

@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHostelInventoryTest.TestJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolHostelInventoryTest {
    private static final UUID CEDAR=UUID.fromString("a5310000-0000-4000-8000-000000000001");
    private static final UUID WILLOW=UUID.fromString("a5310000-0000-4000-8000-000000000002");
    private static final String ROOT="/api/v1/schools/"+CEDAR+"/hostel";
    private static final String OTHER="/api/v1/schools/"+WILLOW+"/hostel";
    private static final String BOTH="hostel-test-both", READ="hostel-test-read", MANAGE="hostel-test-manage";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class TestJwt {
        @Bean JwtDecoder syntheticDecoder() {
            return token -> { throw new JwtException("Use only a synthetic injected principal"); };
        }
    }

    @BeforeAll
    void fixture() throws Exception {
        try(var c=migrationConnection(); var s=c.createStatement()) {
            for (UUID school:new UUID[]{CEDAR,WILLOW}) {
                boolean cedar=school.equals(CEDAR);
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic test school','#164E63','Asia/Kolkata','en-IN',false)
                    """.formatted(school,cedar?"hostel-test-cedar":"hostel-test-willow"));
                for (String subject:new String[]{BOTH,READ,MANAGE,"hostel-test-member"}) {
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+subject+"')");
                    if (subject.equals("hostel-test-member")) continue;
                    UUID role=UUID.randomUUID();
                    s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+subject+"')");
                    if(!subject.equals(MANAGE))
                        s.execute("insert into role_permission values ('"+school+"','"+role+"','hostel.inventory.read')");
                    if(!subject.equals(READ))
                        s.execute("insert into role_permission values ('"+school+"','"+role+"','hostel.inventory.manage')");
                    s.execute("insert into membership_role values ('"+school+"','"+subject+"','"+role+"')");
                }
                // Cedar is enabled for lifecycle/capacity checks; Willow starts unconfigured.
                if(cedar) s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','hostel',true,1)");
            }
        }
    }

    @Test
    void nestedPrivateInventoryEnforcesAuthorizationAndRevision() throws Exception {
        mvc.perform(get(ROOT+"/inventory-capabilities")).andExpect(status().isUnauthorized());
        request(get(OTHER+"/inventory-capabilities"),BOTH,null).andExpect(status().isForbidden());
        request(get(ROOT+"/inventory-capabilities"),"hostel-test-member",null).andExpect(status().isForbidden());
        request(get(ROOT+"/inventory-capabilities"),READ,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canRead").value(true))
            .andExpect(jsonPath("$.canManage").value(false));
        request(get(ROOT+"/inventory-capabilities"),MANAGE,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canRead").value(false)).andExpect(jsonPath("$.canManage").value(true));
        request(get(ROOT+"/buildings"),MANAGE,null).andExpect(status().isForbidden());
        request(post(ROOT+"/buildings"),READ,"{\"code\":\"L-01\",\"label\":\"Main\"}").andExpect(status().isForbidden());
        request(get(ROOT+"/buildings").param("includeInactive","true"),READ,null).andExpect(status().isForbidden());
        request(get(ROOT+"/buildings").param("limit","101"),READ,null).andExpect(status().isBadRequest());
        request(post(ROOT+"/buildings"),MANAGE,"{\"code\":\"L/01\",\"label\":\"Main\"}").andExpect(status().isBadRequest());
        String first=ROOT+"/buildings/"+id(request(post(ROOT+"/buildings"),MANAGE,"{\"code\":\" l-01 \",\"label\":\" Main \"}")
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.code").value("L-01")).andExpect(jsonPath("$.label").value("Main")));
        request(post(ROOT+"/buildings"),MANAGE,"{\"code\":\"L-01\",\"label\":\"Duplicate\"}").andExpect(status().isConflict());
        String second=ROOT+"/buildings/"+id(request(post(ROOT+"/buildings"),MANAGE,"{\"code\":\"L-02\",\"label\":\"Annex\"}")
            .andExpect(status().isCreated()));

        String roomInput="{\"code\":\"r-1\",\"label\":\"Boarding area\",\"floorLabel\":\"Ground\",\"capacity\":2}";
        String room=id(request(post(first+"/rooms"),MANAGE,roomInput).andExpect(status().isCreated())
            .andExpect(jsonPath("$.buildingId").value(last(first))).andExpect(jsonPath("$.revision").value(0)));
        request(post(second+"/rooms"),MANAGE,roomInput).andExpect(status().isCreated());
        request(post(first+"/rooms"),MANAGE,roomInput).andExpect(status().isConflict());
        request(get(second+"/rooms/"+room),READ,null).andExpect(status().isNotFound());
        String beds=first+"/rooms/"+room+"/beds";
        String bed1=id(request(post(beds),MANAGE,"{\"code\":\"slot-1\"}").andExpect(status().isCreated())
            .andExpect(jsonPath("$.roomId").value(room)));
        String bed2=id(request(post(beds),MANAGE,"{\"code\":\"SLOT-2\"}").andExpect(status().isCreated()));
        request(post(beds),MANAGE,"{\"code\":\"SLOT-3\"}").andExpect(status().isConflict());
        String firstPage=parse(request(get(beds).param("limit","1"),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1))).get(0).get("id").asText();
        request(get(beds).param("limit","1").param("after",firstPage),READ,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].id").value(firstPage.equals(bed1)?bed2:bed1));

        String downsize="{\"label\":\"Boarding area\",\"floorLabel\":\"Ground\",\"capacity\":1,\"active\":true,\"expectedRevision\":0}";
        request(put(first+"/rooms/"+room),MANAGE,downsize).andExpect(status().isConflict());
        request(put(beds+"/"+bed1),MANAGE,"{\"active\":false,\"expectedRevision\":0}").andExpect(status().isOk());
        request(get(beds+"/"+bed1),READ,null).andExpect(status().isNotFound());
        request(get(beds+"/"+bed1).param("includeInactive","true"),BOTH,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.active").value(false));
        request(put(first+"/rooms/"+room),MANAGE,downsize).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(1));
        request(put(first+"/rooms/"+room),MANAGE,downsize).andExpect(status().isConflict());
        request(put(beds+"/"+bed1),MANAGE,"{\"active\":true,\"expectedRevision\":1}").andExpect(status().isConflict());

        request(put(first),MANAGE,"{\"label\":\"Main\",\"active\":false,\"expectedRevision\":0}").andExpect(status().isOk());
        request(get(beds),READ,null).andExpect(status().isNotFound());
        request(post(beds),MANAGE,"{\"code\":\"SLOT-3\"}").andExpect(status().isConflict());
        request(get(beds).param("includeInactive","true"),BOTH,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(2));
        request(put(first),MANAGE,"{\"label\":\"Main\",\"active\":true,\"expectedRevision\":1}").andExpect(status().isOk());
        request(get(beds),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));

        // Also-authorized caller may not swap a route's school or ancestry.
        try(var c=migrationConnection();var s=c.createStatement()) {
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+WILLOW+"','hostel',true,1)");
        }
        request(get(first.replace(ROOT,OTHER)),BOTH,null).andExpect(status().isNotFound());
        request(get(beds.replace(ROOT,OTHER)),BOTH,null).andExpect(status().isNotFound());
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR
            +"' and resource_id='"+bed1+"' and action='hostel.bed.updated'")).isEqualTo(1);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR
            +"' and resource_id='"+room+"' and action='hostel.room.updated'")).isEqualTo(1);

        // A raw app connection without transaction scope cannot see either school's rows.
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));
            var s=c.createStatement(); var rows=s.executeQuery("select count(*) from hostel_bed")) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getLong(1)).isZero();
        }
    }

    @Test
    void oneRemainingSlotCannotBeConsumedByTwoConcurrentRequests() throws Exception {
        String root=ROOT+"/buildings/"+id(request(post(ROOT+"/buildings"),MANAGE,"{\"code\":\"RACE\",\"label\":\"Synthetic race block\"}")
            .andExpect(status().isCreated()));
        String room=id(request(post(root+"/rooms"),MANAGE,"{\"code\":\"RACE\",\"label\":\"Room\",\"floorLabel\":\"Ground\",\"capacity\":1}")
            .andExpect(status().isCreated()));
        String beds=root+"/rooms/"+room+"/beds";
        var ready=new CountDownLatch(2);
        var start=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)) {
            var first=pool.submit(()->concurrentCreate(beds,"A",ready,start));
            var second=pool.submit(()->concurrentCreate(beds,"B",ready,start));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();
            start.countDown();
            assertThat(java.util.List.of(first.get(15,TimeUnit.SECONDS),second.get(15,TimeUnit.SECONDS)))
                .containsExactlyInAnyOrder(201,409);
        }
        request(get(beds),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
        assertThat(count("select count(*) from audit_event where target_resource_id='"+room+"' and action='hostel.bed.created'")).isEqualTo(1);
    }

    private ResultActions request(MockHttpServletRequestBuilder builder,String subject,String input) throws Exception {
        if(input!=null) builder.contentType(MediaType.APPLICATION_JSON).content(input);
        return mvc.perform(builder.with(jwt().jwt(j->j.subject(subject))));
    }
    private int concurrentCreate(String beds,String code,CountDownLatch ready,CountDownLatch start) throws Exception {
        ready.countDown();
        if(!start.await(10,TimeUnit.SECONDS)) throw new AssertionError("Synthetic race did not start");
        return request(post(beds),MANAGE,"{\"code\":\""+code+"\"}").andReturn().getResponse().getStatus();
    }
    private JsonNode parse(ResultActions result) throws Exception { return json.readTree(result.andReturn().getResponse().getContentAsString()); }
    private String id(ResultActions result) throws Exception { return parse(result).get("id").asText(); }
    private static String last(String path) { return path.substring(path.lastIndexOf('/')+1); }
    private static java.sql.Connection migrationConnection() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(String sql) throws Exception {
        try(var c=migrationConnection(); var s=c.createStatement(); var rows=s.executeQuery(sql)) {
            if(!rows.next()) throw new AssertionError("Expected aggregate");
            return rows.getLong(1);
        }
    }
}
