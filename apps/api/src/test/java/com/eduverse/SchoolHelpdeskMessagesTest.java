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
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolHelpdeskMessagesTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolHelpdeskMessagesTest {
    private static final UUID SCHOOL=id(1), OTHER_SCHOOL=id(2), CATEGORY=id(3), TICKET=id(4), OTHER_TICKET=id(5);
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String OWN=ROOT+"/my-helpdesk/tickets/"+TICKET, STAFF=ROOT+"/helpdesk/queue/"+TICKET;
    private static final String OWNER="message-test-owner", PEER="message-test-peer", SUPPORT="message-test-agent";
    private static final String READER="message-test-reader", MANAGER="message-test-manage-only", OTHER="message-test-second-agent";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder() {return token->{throw new JwtException("Use only injected synthetic principals");};}
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()) {
            for(UUID school:List.of(SCHOOL,OTHER_SCHOOL)) {
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic messages school','#164E63','UTC','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-message-cedar":"synthetic-message-willow"));
                for(String actor:List.of(OWNER,PEER,SUPPORT,READER,MANAGER,OTHER)) {
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
                    List<String> permissions=switch(actor) {
                        case READER -> List.of("helpdesk.queue.read");
                        case MANAGER -> List.of("helpdesk.queue.manage");
                        case SUPPORT,OTHER -> List.of("helpdesk.queue.read","helpdesk.queue.manage");
                        default -> List.of();
                    };
                    if(!permissions.isEmpty()) grant(s,school,actor,permissions);
                }
            }
            s.execute("""
                insert into helpdesk_category(school_id,id,code,label)
                  values ('%1$s','%2$s','MESSAGE','Synthetic message category');
                insert into helpdesk_ticket(school_id,id,creator_subject,category_id,category_label,title,body) values
                  ('%1$s','%3$s','%4$s','%2$s','Synthetic message category','Synthetic ticket','Immutable initial ticket body'),
                  ('%1$s','%5$s','%4$s','%2$s','Synthetic message category','Synthetic full ticket','Initial body');
                insert into helpdesk_ticket_message(school_id,ticket_id,id,seq,author_subject,author_kind,operation_id,body)
                  select '%1$s','%5$s',gen_random_uuid(),i,'%4$s','MEMBER',gen_random_uuid(),'Synthetic bounded note'
                  from generate_series(1,1000) i;
                """.formatted(SCHOOL,CATEGORY,TICKET,OWNER,OTHER_TICKET));
        }
    }

    @Test
    void scopedImmutableFollowupsWithOrdinalAndReplay() throws Exception {
        mvc.perform(get(OWN+"/messages")).andExpect(status().isUnauthorized());
        request(get(OWN+"/messages"),OWNER,null).andExpect(status().isForbidden());
        enable(SCHOOL); enable(OTHER_SCHOOL);
        request(get(OWN+"/messages"),PEER,null).andExpect(status().isNotFound());
        request(get(STAFF+"/messages"),MANAGER,null).andExpect(status().isForbidden());
        request(get(STAFF.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())+"/messages"),READER,null).andExpect(status().isNotFound());
        request(post(OWN+"/messages"),PEER,payload(UUID.randomUUID(),"Synthetic stranger")).andExpect(status().isNotFound());
        request(post(OWN+"/messages"),OWNER,"{\"body\":\"Missing id\"}").andExpect(status().isBadRequest());
        request(post(OWN+"/messages"),OWNER,"{\"operationId\":\""+UUID.randomUUID()+"\",\"body\":123}")
            .andExpect(status().isBadRequest());
        request(post(OWN+"/messages"),OWNER,payload(UUID.randomUUID(),"bad\\u0000note")).andExpect(status().isBadRequest());
        request(post(OWN+"/messages"),OWNER,payload(UUID.randomUUID()," ".repeat(2401))).andExpect(status().isBadRequest());
        request(get(OWN+"/messages").param("after","-1"),OWNER,null).andExpect(status().isBadRequest());
        request(get(OWN+"/messages").param("limit","101"),OWNER,null).andExpect(status().isBadRequest());
        request(post(STAFF+"/messages"),SUPPORT,payload(UUID.randomUUID(),"Synthetic unclaimed")).andExpect(status().isConflict());
        var capped=OWN.replace(TICKET.toString(),OTHER_TICKET.toString())+"/messages";
        request(get(capped).param("after","999"),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].sequence").value(1000));
        request(post(capped),OWNER,payload(UUID.randomUUID(),"Synthetic no room")).andExpect(status().isConflict());

        UUID operation=UUID.randomUUID();
        String first=parse(request(post(OWN+"/messages"),OWNER,payload(operation,"  Synthetic member note\\r\\nNext line  "))
            .andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.sequence").value(1)).andExpect(jsonPath("$.authorKind").value("MEMBER"))
            .andExpect(jsonPath("$.body").value("Synthetic member note\nNext line"))).get("id").asText();
        request(post(OWN+"/messages"),OWNER,payload(operation,"Synthetic member note\\nNext line")).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(first));
        request(post(OWN+"/messages"),OWNER,payload(operation,"Synthetic changed")).andExpect(status().isConflict());
        request(put(STAFF+"/claim"),SUPPORT,revision(0)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        request(post(STAFF+"/messages"),READER,payload(operation,"Synthetic reader")).andExpect(status().isForbidden());
        request(post(STAFF+"/messages"),MANAGER,payload(operation,"Synthetic write-only")).andExpect(status().isForbidden());
        request(post(STAFF+"/messages"),OTHER,payload(operation,"Synthetic wrong agent")).andExpect(status().isForbidden());

        // Both current participants may append after claim. Independent actor
        // namespaces permit the same operation UUID without sharing messages.
        var ready=new CountDownLatch(2); var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)) {
            var a=pool.submit(()->concurrent(OWN,OWNER,UUID.randomUUID(),"Synthetic member follow-up",ready,go));
            var b=pool.submit(()->concurrent(STAFF,SUPPORT,operation,"Synthetic support follow-up",ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();
            go.countDown();
            assertThat(List.of(a.get(15,TimeUnit.SECONDS),b.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(2,3);
        }
        var firstPage=parse(request(get(OWN+"/messages").param("limit","1"),OWNER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].sequence").value(1)));
        assertThat(firstPage.get(0).size()).isEqualTo(5);
        assertThat(firstPage.toString()).doesNotContain(OWNER,SUPPORT,operation.toString(),"authorSubject","operationId");
        request(get(STAFF+"/messages").param("after","1"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].sequence").value(2))
            .andExpect(jsonPath("$[1].sequence").value(3));
        request(get(OWN),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.body").value("Immutable initial ticket body")).andExpect(jsonPath("$.state").value("IN_PROGRESS"));

        request(put(STAFF+"/resolution"),SUPPORT,"{\"resolution\":\"Synthetic private conclusion\",\"expectedRevision\":1}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        request(post(STAFF+"/messages"),SUPPORT,payload(operation,"Synthetic support follow-up")).andExpect(status().isConflict());
        request(post(OWN+"/messages"),OWNER,payload(operation,"Synthetic member note\\nNext line")).andExpect(status().isConflict());
        request(get(OWN+"/messages"),OWNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        request(get(STAFF+"/messages"),READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3));
        execute("update school_membership set active=false where school_id='"+SCHOOL+"' and subject='"+OWNER+"'");
        request(get(OWN+"/messages"),OWNER,null).andExpect(status().isForbidden());
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and target_resource_id='"+TICKET+"' and action='helpdesk.message.appended'")) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getLong(1)).isEqualTo(3);
        }
    }

    private int concurrent(String route,String actor,UUID operation,String text,CountDownLatch ready,CountDownLatch go) throws Exception {
        ready.countDown();
        if(!go.await(10,TimeUnit.SECONDS)) throw new AssertionError("Synthetic start barrier timed out");
        return parse(request(post(route+"/messages"),actor,payload(operation,text)).andExpect(status().isCreated())).get("sequence").asInt();
    }
    private ResultActions request(MockHttpServletRequestBuilder method,String actor,String body) throws Exception {
        if(body!=null) method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result) throws Exception {return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String payload(UUID operation,String body) {return "{\"operationId\":\""+operation+"\",\"body\":\""+body+"\"}";}
    private static String revision(long value) {return "{\"expectedRevision\":"+value+"}";}
    private static UUID id(long suffix) {return new UUID(0xa600000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql) throws Exception {try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static void enable(UUID school) throws Exception {
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','helpdesk',true,1)");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,List<String> permissions) throws Exception {
        UUID role=UUID.randomUUID();
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String permission:permissions) s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
