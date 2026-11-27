package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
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
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHelpdeskTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolHelpdeskTest {
    private static final UUID SCHOOL=id(1), OTHER_SCHOOL=id(2);
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String SETTINGS=ROOT+"/helpdesk/categories", QUEUE=ROOT+"/helpdesk/queue";
    private static final String STAFF_CAP=ROOT+"/helpdesk/capabilities", MEMBER_CAP=ROOT+"/my-helpdesk/capabilities";
    private static final String TICKETS=ROOT+"/my-helpdesk/tickets", CATEGORIES=ROOT+"/my-helpdesk/categories";
    private static final String CONFIG="helpdesk-test-config", MEMBER="helpdesk-test-creator", OTHER="helpdesk-test-peer";
    private static final String READER="helpdesk-test-reader", OWNER="helpdesk-test-assignee", ALTERNATE="helpdesk-test-other-agent";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder() { return token->{throw new JwtException("Use only injected synthetic principals");}; }
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()) {
            for(UUID school:List.of(SCHOOL,OTHER_SCHOOL)) {
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic helpdesk school','#164E63','UTC','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-helpdesk-cedar":"synthetic-helpdesk-willow"));
                for(String actor:List.of(CONFIG,MEMBER,OTHER,READER,OWNER,ALTERNATE)) {
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
                    List<String> permissions=switch(actor) {
                        case CONFIG -> List.of("helpdesk.categories.manage");
                        case READER -> List.of("helpdesk.queue.read");
                        case OWNER -> List.of("helpdesk.queue.manage");
                        case ALTERNATE -> List.of("helpdesk.queue.read","helpdesk.queue.manage");
                        default -> List.of();
                    };
                    if(!permissions.isEmpty()) grant(s,school,actor,permissions);
                }
            }
        }
    }

    @Test
    void exactPrivateQueueOwnTicketsAndIdempotentRetry() throws Exception {
        mvc.perform(get(CATEGORIES)).andExpect(status().isUnauthorized());
        request(get(CATEGORIES),MEMBER,null).andExpect(status().isForbidden());
        mvc.perform(get(MEMBER_CAP)).andExpect(status().isUnauthorized());
        mvc.perform(get(STAFF_CAP)).andExpect(status().isUnauthorized());
        var disabled=parse(request(get(MEMBER_CAP),MEMBER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.enabled").value(false)));
        assertThat(disabled.size()).isEqualTo(1);
        request(get(STAFF_CAP),CONFIG,null).andExpect(status().isForbidden());
        enable(SCHOOL); enable(OTHER_SCHOOL);
        request(get(MEMBER_CAP),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true));
        request(get(MEMBER_CAP),"helpdesk-test-outside",null).andExpect(status().isForbidden());
        request(get(STAFF_CAP),MEMBER,null).andExpect(status().isForbidden());
        capability(READER,true,false,false);
        capability(OWNER,false,true,false);
        capability(CONFIG,false,false,true);
        capability(ALTERNATE,true,true,false);
        request(get(SETTINGS),READER,null).andExpect(status().isForbidden());
        request(get(QUEUE),CONFIG,null).andExpect(status().isForbidden());
        request(get(QUEUE),OWNER,null).andExpect(status().isForbidden());
        request(get(CATEGORIES),"helpdesk-test-outside",null).andExpect(status().isForbidden());
        request(post(SETTINGS),CONFIG,"{\"code\":\"bad/code\",\"label\":\"Synthetic label\"}").andExpect(status().isBadRequest());
        String category=parse(request(post(SETTINGS),CONFIG,"{\"code\":\" it_help \",\"label\":\" Synthetic IT \"}")
            .andExpect(status().isCreated()).andExpect(jsonPath("$.code").value("IT_HELP"))
            .andExpect(header().string("Cache-Control","no-store"))).get("id").asText();
        request(post(SETTINGS),CONFIG,"{\"code\":\"IT_HELP\",\"label\":\"Duplicate\"}").andExpect(status().isConflict());
        request(get(CATEGORIES),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].label").value("Synthetic IT"));
        request(post(TICKETS.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())),MEMBER,payload(category,null,"Synthetic text"))
            .andExpect(status().isNotFound());

        UUID operation=UUID.randomUUID();
        String payload=payload(category,operation,"Synthetic line one\\nLine two");
        List<MvcResult> pair;
        var ready=new CountDownLatch(2);
        var go=new CountDownLatch(1);
        try(var threads=Executors.newFixedThreadPool(2)) {
            var first=threads.submit(()->openTogether(payload,ready,go));
            var second=threads.submit(()->openTogether(payload,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();
            go.countDown();
            pair=List.of(first.get(15,TimeUnit.SECONDS),second.get(15,TimeUnit.SECONDS));
        }
        assertThat(pair.stream().map(r->r.getResponse().getStatus()).toList()).containsExactlyInAnyOrder(200,201);
        String id=json.readTree(pair.getFirst().getResponse().getContentAsString()).get("id").asText();
        assertThat(json.readTree(pair.getLast().getResponse().getContentAsString()).get("id").asText()).isEqualTo(id);
        String own=TICKETS+"/"+id, queue=QUEUE+"/"+id;
        request(post(TICKETS),MEMBER,payload(category,operation,"Different body")).andExpect(status().isConflict());
        String other=parse(request(post(TICKETS),OTHER,payload).andExpect(status().isCreated())).get("id").asText();
        assertThat(other).isNotEqualTo(id);
        String withoutOperation=parse(request(post(TICKETS),MEMBER,payload(category,null,"Distinct no-op-id ticket"))
            .andExpect(status().isCreated())).get("id").asText();

        request(get(own),OTHER,null).andExpect(status().isNotFound());
        request(put(own+"/cancellation"),OTHER,revision(0)).andExpect(status().isNotFound());
        request(get(own.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())),MEMBER,null).andExpect(status().isNotFound());
        request(get(queue.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())),READER,null).andExpect(status().isNotFound());
        request(put(queue+"/claim"),READER,revision(0)).andExpect(status().isForbidden());
        request(put(queue+"/claim"),OWNER,revision(1)).andExpect(status().isConflict());
        request(put(queue+"/claim"),OWNER,revision(0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("IN_PROGRESS")).andExpect(jsonPath("$.assignedToMe").value(true))
            .andExpect(jsonPath("$.body").doesNotExist()).andExpect(jsonPath("$.title").doesNotExist());
        request(put(queue+"/claim"),ALTERNATE,revision(1)).andExpect(status().isConflict());
        request(put(queue+"/resolution"),ALTERNATE,resolution(1)).andExpect(status().isForbidden());
        request(put(queue+"/resolution"),OWNER,resolution(0)).andExpect(status().isConflict());
        request(put(queue+"/resolution"),OWNER,resolution(1)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("RESOLVED")).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.resolution").doesNotExist()).andExpect(jsonPath("$.body").doesNotExist());
        var receipt=parse(request(get(own),MEMBER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.resolution").value("Synthetic resolved note")));
        assertThat(receipt.toString()).doesNotContain(MEMBER,OWNER,operation.toString(),"creatorSubject","assignedSubject","assignedToMe");
        request(get(own),OTHER,null).andExpect(status().isNotFound());
        request(get(QUEUE).param("state","RESOLVED"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].assignedToMe").value(false));
        request(put(own+"/cancellation"),MEMBER,revision(2)).andExpect(status().isConflict());

        request(put(QUEUE+"/"+withoutOperation+"/claim"),OWNER,revision(0)).andExpect(status().isOk());
        request(put(TICKETS+"/"+withoutOperation+"/cancellation"),MEMBER,revision(1)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("CANCELLED")).andExpect(jsonPath("$.revision").value(2));
        request(put(QUEUE+"/"+withoutOperation+"/resolution"),OWNER,resolution(2)).andExpect(status().isConflict());

        request(put(SETTINGS+"/"+category),CONFIG,"{\"label\":\"Renamed\",\"enabled\":false,\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false));
        request(put(SETTINGS+"/"+category),CONFIG,"{\"label\":\"Stale\",\"enabled\":true,\"expectedRevision\":0}")
            .andExpect(status().isConflict());
        request(get(CATEGORIES),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        request(post(TICKETS),MEMBER,payload(category,UUID.randomUUID(),"New case closed")).andExpect(status().isNotFound());
        request(post(TICKETS),MEMBER,payload).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(id))
            .andExpect(jsonPath("$.categoryLabel").value("Synthetic IT")).andExpect(jsonPath("$.state").value("RESOLVED"));
        request(get(TICKETS),OTHER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(other));
        execute("update school_membership set active=false where school_id='"+SCHOOL+"' and subject='"+MEMBER+"'");
        request(get(own),MEMBER,null).andExpect(status().isForbidden());
        request(get(MEMBER_CAP),MEMBER,null).andExpect(status().isForbidden());
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and resource_id='"+id+"' and action like 'helpdesk.ticket.%'")) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getLong(1)).isEqualTo(3);
        }
    }

    private void capability(String actor,boolean read,boolean manage,boolean configure) throws Exception {
        var body=parse(request(get(STAFF_CAP),actor,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canRead").value(read))
            .andExpect(jsonPath("$.canManage").value(manage)).andExpect(jsonPath("$.canConfigure").value(configure)));
        assertThat(body.size()).isEqualTo(3);
    }
    private MvcResult openTogether(String payload,CountDownLatch ready,CountDownLatch go) throws Exception {
        ready.countDown();
        if(!go.await(10,TimeUnit.SECONDS)) throw new AssertionError("Synthetic start barrier timed out");
        return request(post(TICKETS),MEMBER,payload).andReturn();
    }
    private ResultActions request(MockHttpServletRequestBuilder method,String actor,String body) throws Exception {
        if(body!=null) method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result) throws Exception {return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String payload(String id,UUID operation,String body) {
        return "{\"categoryId\":\""+id+"\",\"title\":\" Synthetic title \",\"body\":\""+body+"\""
            +(operation==null?"":",\"operationId\":\""+operation+"\"")+"}";
    }
    private static String revision(long value) {return "{\"expectedRevision\":"+value+"}";}
    private static String resolution(long value) {return "{\"resolution\":\" Synthetic resolved note \",\"expectedRevision\":"+value+"}";}
    private static UUID id(long suffix) {return new UUID(0xa590000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql) throws Exception {try(var c=db();var s=c.createStatement()) {s.executeUpdate(sql);}}
    private static void enable(UUID school) throws Exception {
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','helpdesk',true,1)");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,List<String> permissions) throws Exception {
        UUID role=UUID.randomUUID();
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String permission:permissions)
            s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
