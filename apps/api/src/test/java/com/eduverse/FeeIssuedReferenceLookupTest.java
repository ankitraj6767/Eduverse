package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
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

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(FeeIssuedReferenceLookupTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class FeeIssuedReferenceLookupTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2), YEAR=id(3), PLAN=id(4), OTHER_PLAN=id(5), STUDENT=id(6);
    private static final String READER="reference-test-fee-reader", ISSUE_ONLY="reference-test-issue-only", MANAGE_ONLY="reference-test-manage-only";
    private static final String ISSUED="FEE-"+"A".repeat(32), DRAFT="FEE-"+"B".repeat(32), OTHER="FEE-"+"C".repeat(32),
        MISSING="FEE-"+"D".repeat(32);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }

    @Test void exactIssuedLocatorNeverSubstitutesDraftOrAnotherSchoolAndRecordsNoAction()throws Exception {
        seed(CEDAR);
        seed(WILLOW);
        invoice(CEDAR,id(11),PLAN,ISSUED,true);
        invoice(CEDAR,id(12),OTHER_PLAN,DRAFT,false);
        invoice(WILLOW,id(13),PLAN,ISSUED,true);
        invoice(WILLOW,id(14),OTHER_PLAN,OTHER,true);
        long before=countAudit();
        mvc.perform(post(path(CEDAR)).contentType(MediaType.APPLICATION_JSON).content(input(ISSUED))).andExpect(status().isUnauthorized());
        mvc.perform(get(path(CEDAR)).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isMethodNotAllowed());
        mvc.perform(post(path(CEDAR)).contentType(MediaType.TEXT_PLAIN).content(ISSUED).with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isUnsupportedMediaType());
        for(String role:List.of(ISSUE_ONLY,MANAGE_ONLY))call(CEDAR,role,input(ISSUED)).andExpect(status().isForbidden());
        var exact=call(CEDAR,READER,input(" "+ISSUED.toLowerCase(java.util.Locale.ROOT)+" "))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.id").value(id(11).toString())).andExpect(jsonPath("$.planId").value(PLAN.toString()))
            .andExpect(jsonPath("$.issuedAt").isNotEmpty()).andReturn().getResponse();
        assertThat(json.readTree(exact.getContentAsString()).size()).isEqualTo(3);
        assertThat(exact.getContentAsString()).doesNotContain(ISSUED,STUDENT.toString(),"student","amount","receipt","line","balance");
        // Independent ordinary staff detail must bind this opaque locator to a
        // sole issued record, with a private complete response and no write.
        var detail=readDetail(CEDAR,READER,id(11))
            .andExpect(status().isOk()).andExpect(header().doesNotExist("Content-Range"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.invoice.id").value(id(11).toString()))
            .andExpect(jsonPath("$.invoice.studentId").value(STUDENT.toString()))
            .andExpect(jsonPath("$.invoice.state").value("ISSUED"))
            .andExpect(jsonPath("$.invoice.reference").value(ISSUED))
            .andExpect(jsonPath("$.totalMinor").value(100))
            .andReturn().getResponse();
        assertThat(detail.getHeader("Cache-Control")).contains("no-store").doesNotContain("public");
        assertThat(json.readTree(detail.getContentAsString()).path("invoice").path("issuedAt"))
            .isEqualTo(json.readTree(exact.getContentAsString()).path("issuedAt"));
        readDetail(WILLOW,READER,id(11)).andExpect(status().isNotFound());
        for(String role:List.of(ISSUE_ONLY,MANAGE_ONLY))
            readDetail(CEDAR,role,id(11)).andExpect(status().isForbidden());
        call(WILLOW,READER,input(ISSUED)).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(id(13).toString()));
        for(String missing:List.of(DRAFT,OTHER,MISSING)) {
            call(CEDAR,READER,input(missing)).andExpect(status().isNotFound())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        }
        for(String bad:List.of("{}", "{\"reference\":77}", "{\"reference\":null}", input("FEE-AAAA"), input("https://example.test"),
                input(ISSUED)+"{}", "{\"reference\":\""+ISSUED+"\",\"reference\":\""+DRAFT+"\"}",
                "{\"reference\":\""+ISSUED+"\",\"student\":\"peer\"}")) {
            var denied=call(CEDAR,READER,bad).andExpect(status().isBadRequest()).andReturn().getResponse();
            assertThat(denied.getContentAsString()).doesNotContain(ISSUED,DRAFT);
        }
        execute("update school_membership set active=false where school_id='%s' and subject='%s'".formatted(CEDAR,READER));
        call(CEDAR,READER,input(ISSUED)).andExpect(status().isForbidden());
        readDetail(CEDAR,READER,id(11)).andExpect(status().isForbidden());
        call(WILLOW,READER,input(ISSUED)).andExpect(status().isOk());
        assertThat(countAudit()).isEqualTo(before);
    }

    private ResultActions readDetail(UUID school,String actor,UUID invoice)throws Exception {
        return mvc.perform(get("/api/v1/schools/"+school+"/fee-invoices/"+invoice)
            .with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions call(UUID school,String actor,String body)throws Exception {
        return mvc.perform(post(path(school)).with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static String path(UUID school){return "/api/v1/schools/"+school+"/fee-invoices/issued/reference-lookup";}
    private static String input(String ref){return "{\"reference\":\""+ref+"\"}";}
    private static UUID id(long n){return new UUID(0xa71344e100004000L,0x8000000000000000L+n);}
    private static void seed(UUID school)throws Exception{
        execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values('%s','reference-test-%s','Synthetic school','#123456','Asia/Kolkata','en-IN',false)"
            .formatted(school,school.toString().substring(28)));
        execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values('%s','%s','Synthetic year','2026-01-01','2027-12-31')"
            .formatted(school,YEAR));
        execute("insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values('%1$s','%2$s','%4$s','Synthetic plan A','INR',true,1),('%1$s','%3$s','%4$s','Synthetic plan B','INR',true,1)"
            .formatted(school,PLAN,OTHER_PLAN,YEAR));
        execute("insert into student(school_id,id,student_number,display_name) values('%s','%s','SYNTH-REF','Synthetic fictional learner')"
            .formatted(school,STUDENT));
        grant(school,READER,"fees.read",id(21));
        grant(school,ISSUE_ONLY,"fees.issue",id(22));
        grant(school,MANAGE_ONLY,"fees.manage",id(23));
    }
    private static void grant(UUID school,String actor,String permission,UUID role)throws Exception{
        execute("insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
        execute("insert into school_role(school_id,id,label) values('%s','%s','%s')".formatted(school,role,actor));
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
        execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,permission));
    }
    private static void invoice(UUID school,UUID invoice,UUID plan,String ref,boolean issued)throws Exception {
        execute("""
            insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,issued_at,revision)
            values('%s','%s','%s','%s','%s','INR','%s',%s,%d)
            """.formatted(school,invoice,plan,STUDENT,ref,issued?"ISSUED":"DRAFT",issued?"clock_timestamp()":"null",issued?1:0));
        execute("insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values('%s','%s',1,'Synthetic installment',100,'2026-10-01')"
            .formatted(school,invoice));
    }
    private static long countAudit()throws Exception {
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select count(*) from audit_event where school_id in ('"+CEDAR+"','"+WILLOW+"')")){
            if(!r.next())throw new AssertionError("No audit count");
            return r.getLong(1);
        }
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static java.sql.Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
