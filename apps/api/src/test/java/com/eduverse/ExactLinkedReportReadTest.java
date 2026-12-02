package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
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
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Exact guardian HTML selection, ordinary API lifecycle and disposable PostgreSQL only. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(ExactLinkedReportReadTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ExactLinkedReportReadTest {
    private static final UUID SCHOOL=id(1), FOREIGN=id(2), YEAR=id(3), TERM=id(4), CLASS=id(5),
        CHILD=id(6), PEER=id(7), TEMPLATE=id(8), ROLE=id(9), OTHER_CARD=id(10);
    private static final String MANAGER="synthetic-exact-html-manager", GUARDIAN="synthetic-exact-html-guardian",
        OTHER="synthetic-exact-html-peer-guardian", PRIVATE_LABEL="Synthetic exact HTML learner";
    private static final String CURSOR="X-Eduverse-Report-Cursor", VERSION="X-Eduverse-Report-Version",
        SELECTED="X-Eduverse-Report-Selection";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return bearer->{throw new JwtException("Synthetic injected principals only");};}
    }

    @BeforeAll
    void seed()throws Exception {
        for(var school:List.of(SCHOOL,FOREIGN)) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','exact-html-%2$s','Synthetic HTML school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','attendance',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','Synthetic year','2025-01-01','2025-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%3$s','%4$s','Synthetic term','2025-01-01','2025-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%3$s','%5$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%6$s','SYN-EXACT-CHILD','%9$s'),('%1$s','%7$s','SYN-EXACT-PEER','Synthetic peer');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%3$s','%6$s','%5$s'),('%1$s','%3$s','%7$s','%5$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%8$s','exact-html','Synthetic report',1);
                insert into report_card_template_section values('%1$s','%8$s',1,'ATTENDANCE_SUMMARY','Synthetic section');
                """.formatted(school,school.toString().substring(34),YEAR,TERM,CLASS,CHILD,PEER,TEMPLATE,PRIVATE_LABEL));
            execute("insert into school_membership(school_id,subject) values('%1$s','%2$s'),('%1$s','%3$s'),('%1$s','%4$s')"
                .formatted(school,MANAGER,GUARDIAN,OTHER));
            execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic exact HTML operator')"
                .formatted(school,ROLE));
            execute("insert into membership_role values('%s','%s','%s')".formatted(school,MANAGER,ROLE));
            for(String p:List.of("academics.manage","reports.cards.draft","reports.cards.approve","reports.cards.publish"))
                execute("insert into role_permission values('%s','%s','%s')".formatted(school,ROLE,p));
            guardian(school,CHILD,school.equals(SCHOOL)?GUARDIAN:OTHER);
            guardian(school,PEER,OTHER);
        }
    }

    @Test
    void exactLinkedProjectionStopsAtSupersessionWithdrawalAndLinkRevocation()throws Exception {
        draft(SCHOOL,0); transition(SCHOOL,"APPROVE",0,1); transition(SCHOOL,"RELEASE",1,1);
        draft(FOREIGN,0); transition(FOREIGN,"APPROVE",0,1); transition(FOREIGN,"RELEASE",1,1);
        UUID cursor=cursor(SCHOOL,GUARDIAN);
        UUID foreign=cursor(FOREIGN,OTHER);
        final String target=family(SCHOOL,CHILD)+"/exact";

        mvc.perform(exact(target,cursor,1)).andExpect(status().isUnauthorized());
        read(req(exact(target,cursor,1),GUARDIAN),1);
        read(req(exact(family(FOREIGN,CHILD)+"/exact",foreign,1),OTHER),1);
        unavailable(req(exact(target,cursor,1),OTHER));
        unavailable(req(exact(target,cursor,1),MANAGER));
        unavailable(req(exact(family(FOREIGN,CHILD)+"/exact",foreign,1),GUARDIAN));
        unavailable(req(exact(family(SCHOOL,PEER)+"/exact",cursor,1),OTHER));
        unavailable(req(exact(target,OTHER_CARD,1),GUARDIAN));
        unavailable(req(exact(target,foreign,1),GUARDIAN));
        unavailable(req(exact(target,cursor,2),GUARDIAN));

        req(get(target),GUARDIAN).andExpect(status().isBadRequest())
            .andExpect(header().string(HttpHeaders.CACHE_CONTROL,"no-store")).andExpect(header().doesNotExist(SELECTED));
        req(exact(target,cursor,1).header(VERSION,"1"),GUARDIAN).andExpect(status().isBadRequest())
            .andExpect(header().doesNotExist(SELECTED));

        draft(SCHOOL,1); transition(SCHOOL,"APPROVE",2,2);
        read(req(exact(target,cursor,1),GUARDIAN),1);
        transition(SCHOOL,"RELEASE",3,2);
        unavailable(req(exact(target,cursor,1),GUARDIAN));
        read(req(exact(target,cursor,2),GUARDIAN),2);
        req(get(family(SCHOOL,CHILD)),GUARDIAN).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2))
            .andExpect(header().doesNotExist(SELECTED));

        transition(SCHOOL,"WITHDRAW",4,2);
        unavailable(req(exact(target,cursor,2),GUARDIAN));
        transition(SCHOOL,"RELEASE",5,2);
        read(req(exact(target,cursor,2),GUARDIAN),2);
        execute("update guardian_relationship set revoked_at=now() where school_id='%s' and student_id='%s' and subject='%s'"
            .formatted(SCHOOL,CHILD,GUARDIAN));
        unavailable(req(exact(target,cursor,2),GUARDIAN));
        read(req(exact(family(FOREIGN,CHILD)+"/exact",foreign,1),OTHER),1);
    }

    private static void read(ResultActions result,int version)throws Exception {
        result.andExpect(status().isOk()).andExpect(header().string(HttpHeaders.CACHE_CONTROL,"no-store"))
            .andExpect(header().string(SELECTED,"exact-v1")).andExpect(jsonPath("$.version").value(version))
            .andExpect(jsonPath("$.studentName").value(PRIVATE_LABEL))
            .andExpect(jsonPath("$.studentId").doesNotExist()).andExpect(jsonPath("$.cardId").doesNotExist());
    }

    private static void unavailable(ResultActions result)throws Exception {
        result.andExpect(status().isNotFound()).andExpect(header().string(HttpHeaders.CACHE_CONTROL,"no-store"))
            .andExpect(header().doesNotExist(SELECTED)).andExpect(content().string(not(containsString(PRIVATE_LABEL))));
    }

    private UUID cursor(UUID school,String actor)throws Exception {
        var response=req(get("/api/v1/schools/"+school+"/my-report-cards/children/"+CHILD),actor)
            .andExpect(status().isOk()).andReturn().getResponse();
        return UUID.fromString(json.readTree(response.getContentAsString()).get(0).get("cursor").asText());
    }

    private void draft(UUID school,int revision)throws Exception {
        req(put(report(school)).contentType(MediaType.APPLICATION_JSON)
            .content("{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,revision)),MANAGER)
            .andExpect(status().isOk());
    }

    private void transition(UUID school,String action,int revision,int version)throws Exception {
        req(put(report(school)+"/review").contentType(MediaType.APPLICATION_JSON)
            .content("{\"action\":\"%s\",\"expectedReviewRevision\":%d,\"version\":%d}".formatted(action,revision,version)),MANAGER)
            .andExpect(status().isOk());
    }

    private ResultActions req(MockHttpServletRequestBuilder request,String actor)throws Exception {
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static MockHttpServletRequestBuilder exact(String url,UUID cursor,int version) {
        return get(url).header(CURSOR,cursor.toString()).header(VERSION,Integer.toString(version));
    }
    private static String root(UUID school){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+TERM;}
    private static String family(UUID school,UUID child){return root(school)+"/my-report-card/children/"+child;}
    private static String report(UUID school){return root(school)+"/students/"+CHILD+"/report-card";}
    private static UUID id(int n){return UUID.fromString("e7070000-0000-4000-8000-%012x".formatted(n));}
    private static void guardian(UUID school,UUID child,String subject)throws Exception {
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values('%s','%s','%s','2025-01-01T00:00:00Z')"
            .formatted(school,child,subject));
    }
    private static void execute(String sql)throws Exception {
        try(var connection=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                System.getenv("EDU_MIGRATION_PASSWORD"));var statement=connection.createStatement()) {
            statement.execute(sql);
        }
    }
}
