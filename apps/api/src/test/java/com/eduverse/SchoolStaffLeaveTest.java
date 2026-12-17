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
@Import(SchoolStaffLeaveTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolStaffLeaveTest {
    private static final UUID SCHOOL=id(1), SECOND=id(2);
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String CATEGORIES=ROOT+"/staff-leave/categories", OWN=ROOT+"/my-staff-leave/requests", QUEUE=ROOT+"/staff-leave/review";
    private static final String CAP=ROOT+"/staff-leave/capabilities";
    private static final String CONFIG="leave-test-admin", ALICE="leave-test-first", BOB="leave-test-other", REVIEWER="leave-test-reviewer";
    private static final String TZ="Pacific/Kiritimati";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder() {return token->{throw new JwtException("Use only injected synthetic principals");};}
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()) {
            try(var rows=s.executeQuery("select (clock_timestamp() at time zone '"+TZ+"')::date")) {
                assertThat(rows.next()).isTrue();
                today=rows.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(SCHOOL,SECOND)) {
                s.execute("""
                    insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values ('%s','%s','Synthetic leave school','#164E63','%s','en-IN',false)
                    """.formatted(school,school.equals(SCHOOL)?"synthetic-leave-cedar":"synthetic-leave-willow",TZ));
                grant(s,school,CONFIG,List.of("leave.categories.manage"));
                grant(s,school,ALICE,List.of("leave.request","leave.review"));
                grant(s,school,BOB,List.of("leave.request"));
                grant(s,school,REVIEWER,List.of("leave.review"));
                s.execute("insert into school_membership(school_id,subject) values ('"+school+"','leave-test-unprivileged')");
            }
        }
    }

    @Test
    void schoolLocalOverlapAndExactIndependentReview() throws Exception {
        mvc.perform(get(OWN)).andExpect(status().isUnauthorized());
        mvc.perform(get(CAP)).andExpect(status().isUnauthorized());
        act(get(OWN),ALICE,null,null).andExpect(status().isForbidden());
        act(get(CAP),ALICE,null,null).andExpect(status().isForbidden());
        enable(SCHOOL);enable(SECOND);
        capability(ALICE,true,true,false);
        capability(BOB,true,false,false);
        capability(REVIEWER,false,true,false);
        capability(CONFIG,false,false,true);
        act(get(CAP),"leave-test-unprivileged",null,null).andExpect(status().isForbidden());
        act(get(CAP),"leave-test-outsider",null,null).andExpect(status().isForbidden());
        act(get(OWN),REVIEWER,null,null).andExpect(status().isForbidden());
        act(get(QUEUE),BOB,null,null).andExpect(status().isForbidden());
        act(get(CATEGORIES),REVIEWER,null,null).andExpect(status().isForbidden());
        String category=parse(act(post(CATEGORIES),CONFIG,null,"{\"code\":\" leave_gen \",\"label\":\" General leave \"}")
            .andExpect(status().isCreated()).andExpect(jsonPath("$.code").value("LEAVE_GEN"))
            .andExpect(header().string("Cache-Control","no-store"))).get("id").asText();
        act(post(CATEGORIES),CONFIG,null,"{\"code\":\"LEAVE_GEN\",\"label\":\"Duplicate\"}").andExpect(status().isConflict());

        for(String invalid:List.of(payload(category,today.minusDays(1),today,UUID.randomUUID()),
            payload(category,today.plusDays(1),today,UUID.randomUUID()),payload(category,today,today.plusDays(30),UUID.randomUUID())))
            act(post(OWN),ALICE,"Synthetic Educator",invalid).andExpect(status().isBadRequest());
        act(post(OWN.replace(SCHOOL.toString(),SECOND.toString())),ALICE,null,payload(category,today,today,UUID.randomUUID()))
            .andExpect(status().isNotFound());
        UUID op=UUID.randomUUID();
        String request=payload(category,today,today.plusDays(29),op);
        String first=parse(act(post(OWN),ALICE,"Synthetic Educator",request).andExpect(status().isCreated())
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.staffLabel").doesNotExist())).get("id").asText();
        String own=OWN+"/"+first, review=QUEUE+"/"+first;
        act(post(OWN),ALICE,"Changed Staff Name",request).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first));
        act(post(OWN),ALICE,null,payload(category,today.plusDays(1),today.plusDays(29),op)).andExpect(status().isConflict());
        act(post(OWN),ALICE,null,payload(category,today.plusDays(29),today.plusDays(30),UUID.randomUUID())).andExpect(status().isConflict());
        act(get(own),BOB,null,null).andExpect(status().isNotFound());
        act(get(own.replace(SCHOOL.toString(),SECOND.toString())),ALICE,null,null).andExpect(status().isNotFound());
        act(get(review.replace(SCHOOL.toString(),SECOND.toString())),REVIEWER,null,null).andExpect(status().isNotFound());
        act(get(QUEUE),ALICE,null,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        var staff=parse(act(get(review),REVIEWER,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.staffLabel").value("Synthetic Educator")));
        assertThat(staff.toString()).doesNotContain(ALICE,REVIEWER,op.toString(),"staffSubject","reviewerSubject","email");
        act(put(review+"/decision"),ALICE,null,decision("APPROVE",0)).andExpect(status().isForbidden());
        act(put(review+"/decision"),REVIEWER,null,decision("APPROVE",1)).andExpect(status().isConflict());
        act(put(review+"/decision"),REVIEWER,null,decision("APPROVE",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("APPROVED")).andExpect(jsonPath("$.revision").value(1));
        act(put(own+"/withdrawal"),ALICE,null,revision(1)).andExpect(status().isConflict());
        act(post(OWN),ALICE,null,payload(category,today.plusDays(1),today.plusDays(1),UUID.randomUUID())).andExpect(status().isConflict());

        String pending=parse(act(post(OWN),BOB,"synthetic@example.invalid",payload(category,today,today,UUID.randomUUID()))
            .andExpect(status().isCreated())).get("id").asText();
        act(get(QUEUE+"/"+pending),REVIEWER,null,null).andExpect(status().isOk()).andExpect(jsonPath("$.staffLabel").value("Staff member"));
        act(put(QUEUE+"/"+pending+"/decision"),REVIEWER,null,decision("REJECT",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("REJECTED"));
        String again=parse(act(post(OWN),BOB,BOB,payload(category,today,today,UUID.randomUUID())).andExpect(status().isCreated())).get("id").asText();
        act(get(QUEUE+"/"+again),REVIEWER,null,null).andExpect(status().isOk()).andExpect(jsonPath("$.staffLabel").value("Staff member"));
        act(put(OWN+"/"+again+"/withdrawal"),ALICE,null,revision(0)).andExpect(status().isNotFound());
        act(put(OWN+"/"+again+"/withdrawal"),BOB,null,revision(1)).andExpect(status().isConflict());
        act(put(OWN+"/"+again+"/withdrawal"),BOB,null,revision(0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("WITHDRAWN"));
        var ready=new CountDownLatch(2); var go=new CountDownLatch(1);
        try(var pool=Executors.newFixedThreadPool(2)) {
            var one=pool.submit(()->concurrent(category,today.plusDays(30),today.plusDays(31),ready,go));
            var two=pool.submit(()->concurrent(category,today.plusDays(31),today.plusDays(32),ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();
            go.countDown();
            assertThat(List.of(one.get(15,TimeUnit.SECONDS),two.get(15,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);
        }
        pendingReviewKeepsExactSnapshotAfterCategoryRetirement(category);
        act(post(OWN),ALICE,null,request).andExpect(status().isOk()).andExpect(jsonPath("$.categoryLabel").value("General leave"));
        act(post(OWN),ALICE,null,payload(category,today.plusDays(60),today.plusDays(60),UUID.randomUUID())).andExpect(status().isNotFound());
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and resource_id='"+first+"' and action like 'leave.request.%'")) {
            assertThat(rows.next()).isTrue();assertThat(rows.getLong(1)).isEqualTo(2);
        }
    }
    private void pendingReviewKeepsExactSnapshotAfterCategoryRetirement(String category) throws Exception {
        var requestedDay=today.plusDays(45);
        var operation=UUID.randomUUID();
        String body=payload(category,requestedDay,requestedDay,operation);
        var initial=parse(act(post(OWN),BOB,"Synthetic Pending Staff",body).andExpect(status().isCreated())
            .andExpect(jsonPath("$.categoryLabel").value("General leave")).andExpect(jsonPath("$.revision").value(0)));
        String pending=initial.get("id").asText(), owner=OWN+"/"+pending, review=QUEUE+"/"+pending;
        act(get(review),REVIEWER,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.revision").value(0));

        act(put(CATEGORIES+"/"+category),CONFIG,null,"{\"label\":\"Renamed\",\"enabled\":false,\"expectedRevision\":0}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.revision").value(1));
        assertThat(parse(act(get(owner),BOB,null,null).andExpect(status().isOk()))).isEqualTo(initial);
        assertThat(parse(act(post(OWN),BOB,"Updated Synthetic Label",body).andExpect(status().isOk()))).isEqualTo(initial);
        act(post(OWN),BOB,null,payload(category,requestedDay.plusDays(1),requestedDay.plusDays(1),UUID.randomUUID()))
            .andExpect(status().isNotFound());
        var reviewed=parse(act(get(review),REVIEWER,null,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(pending)).andExpect(jsonPath("$.categoryLabel").value("General leave"))
            .andExpect(jsonPath("$.startsOn").value(requestedDay.toString()))
            .andExpect(jsonPath("$.state").value("PENDING")).andExpect(jsonPath("$.revision").value(0)));
        assertThat(reviewed.toString()).doesNotContain(BOB,REVIEWER,operation.toString(),"staffSubject","reviewerSubject");
        act(put(review+"/decision"),REVIEWER,null,decision("APPROVE",0)).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(pending)).andExpect(jsonPath("$.categoryLabel").value("General leave"))
            .andExpect(jsonPath("$.state").value("APPROVED")).andExpect(jsonPath("$.revision").value(1));
        act(put(review+"/decision"),REVIEWER,null,decision("REJECT",1)).andExpect(status().isConflict());
        act(get(owner),BOB,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.categoryLabel").value("General leave")).andExpect(jsonPath("$.state").value("APPROVED"))
            .andExpect(jsonPath("$.revision").value(1));

        try(var c=db();var q=c.prepareStatement("""
            select actor_subject,action from audit_event where school_id=? and resource_id=?
            """)){
            q.setObject(1,SCHOOL);
            q.setObject(2,UUID.fromString(pending));
            var events=new java.util.ArrayList<String>();
            try(var rows=q.executeQuery()){
                while(rows.next()) events.add(rows.getString(1)+":"+rows.getString(2));
            }
            assertThat(events).containsExactlyInAnyOrder(BOB+":leave.request.created",REVIEWER+":leave.request.approved");
        }
    }

    private void capability(String actor,boolean request,boolean review,boolean configure) throws Exception {
        var result=parse(act(get(CAP),actor,null,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.canRequest").value(request))
            .andExpect(jsonPath("$.canReview").value(review)).andExpect(jsonPath("$.canConfigure").value(configure))
            .andExpect(jsonPath("$.schoolToday").value(today.toString())));
        assertThat(result.size()).isEqualTo(4);
    }

    private int concurrent(String category,LocalDate from,LocalDate to,CountDownLatch ready,CountDownLatch go) throws Exception {
        ready.countDown();
        if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Synthetic test coordination timeout");
        return act(post(OWN),ALICE,null,payload(category,from,to,UUID.randomUUID())).andReturn().getResponse().getStatus();
    }
    private ResultActions act(MockHttpServletRequestBuilder method,String actor,String name,String body) throws Exception {
        if(body!=null)method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->{j.subject(actor);if(name!=null)j.claim("name",name);})));
    }
    private JsonNode parse(ResultActions result) throws Exception {return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private static String payload(String category,LocalDate from,LocalDate to,UUID op) {
        return "{\"categoryId\":\""+category+"\",\"startsOn\":\""+from+"\",\"endsOn\":\""+to+"\",\"operationId\":\""+op+"\"}";
    }
    private static String revision(long expected) {return "{\"expectedRevision\":"+expected+"}";}
    private static String decision(String value,long expected) {return "{\"decision\":\""+value+"\",\"expectedRevision\":"+expected+"}";}
    private static UUID id(long suffix){return new UUID(0xa610000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void enable(UUID school) throws Exception {
        try(var c=db();var s=c.createStatement()){
            s.execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+school+"','leave',true,1)");
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,List<String> permissions) throws Exception {
        UUID role=UUID.randomUUID();
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String permission:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
