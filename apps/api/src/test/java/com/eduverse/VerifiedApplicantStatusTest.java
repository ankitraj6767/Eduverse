package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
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
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(VerifiedApplicantStatusTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class VerifiedApplicantStatusTest {
    private static final UUID MAIN=id(1),OTHER=id(2),CHANGE=id(3),PIPELINE=id(4),FORM=id(5),ALTERNATE=id(6),ROLE=id(7);
    private static final String ORIG="synthetic-verified-status-owner",PEER="synthetic-verified-status-peer",STAFF="synthetic-outcome-staff";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only injected synthetic principals allowed");};}
    }

    @BeforeAll
    void seedFormsWithRealApplicantReceipts()throws Exception{
        for(var school:List.of(MAIN,OTHER,CHANGE)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                   values('%1$s','%2$s','Synthetic status school','#164E63','UTC','en-IN',true);
                insert into admission_pipeline(school_id,id,label) values('%1$s','%3$s','Synthetic pipeline');
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values
                   ('%1$s','%3$s','open','New',true,'OPEN',0),('%1$s','%3$s','end','Decision',false,'REJECTED',1);
                insert into admission_transition values('%1$s','%3$s','open','end');
                insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
                   values('%1$s','%4$s','%3$s','exact-form','Synthetic form','Synthetic guidance','[]',true,1),
                         ('%1$s','%5$s','%3$s','other-form','Synthetic form','Synthetic guidance','[]',true,1);
                insert into school_membership(school_id,subject) values('%1$s','%6$s');
                insert into school_role(school_id,id,label) values('%1$s','%7$s','Synthetic decision');
                insert into membership_role values('%1$s','%6$s','%7$s');
                insert into role_permission values ('%1$s','%7$s','admissions.read'),('%1$s','%7$s','admissions.transition'),
                    ('%1$s','%7$s','admissions.decide');
                """.formatted(school,slug(school),PIPELINE,FORM,ALTERNATE,STAFF,ROLE));
            submit(school==OTHER?PEER:ORIG,school);
        }
    }

    @Test
    void verifiedOriginalSubjectOnlyAndLegacyReceiptIsUnchanged()throws Exception {
        mvc.perform(get(path(MAIN))).andExpect(status().isUnauthorized());
        call(get(path(MAIN)),claims(ORIG,false,"synthetic@example.test"),null).andExpect(status().isForbidden());
        call(get(path(MAIN)),claims(ORIG,true,"   "),null).andExpect(status().isForbidden());
        call(get(path(MAIN)),claims(ORIG,true,null),null).andExpect(status().isForbidden());
        call(get(path(MAIN)),claims(PEER,true,"synthetic@example.test"),null).andExpect(status().isNotFound());
        call(get(path(OTHER)),claims(ORIG,true,"synthetic@example.test"),null).andExpect(status().isNotFound());
        call(get(path(MAIN).replace("exact-form","other-form")),claims(ORIG,true,"synthetic@example.test"),null)
            .andExpect(status().isNotFound());
        call(get(path(MAIN).replace(slug(MAIN),"unknown-school")),claims(ORIG,true,"synthetic@example.test"),null)
            .andExpect(status().isNotFound());
        var before=audits(MAIN);
        var legacy=json.readTree(call(get(receipt(MAIN)),claims(ORIG,false,"synthetic@example.test"),null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.reference").isString()).andReturn().getResponse().getContentAsString());
        assertThat(verified(MAIN,"OPEN")).isEqualTo(OffsetDateTime.parse(legacy.get("submittedAt").asText()));
        assertThat(scalar("select count(*) from school_membership where school_id='"+MAIN+"' and subject='"+ORIG+"'")).isZero();
        assertThat(audits(MAIN)).isEqualTo(before);
    }

    @Test
    void closedPublicationAndStaffOutcomeKeepExactTimestampWithoutModuleReads()throws Exception {
        var before=audits(CHANGE);
        OffsetDateTime initial=verified(CHANGE,"OPEN");
        UUID id=caseId(CHANGE);
        call(post("/api/v1/schools/"+CHANGE+"/admission-cases/"+id+"/moves"),claims(STAFF,true,"synthetic@example.test"),
            "{\"targetStage\":\"end\",\"expectedRevision\":0}").andExpect(status().isOk());
        execute("update public_admission_form set enabled=false where school_id='"+CHANGE+"' and id='"+FORM+"';"
            +"update school set public_enabled=false where id='"+CHANGE+"'");
        mvc.perform(get(form(CHANGE))).andExpect(status().isNotFound());
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.execute("lock table school_module_setting,school_module_catalog in access exclusive mode");
            }
            try{assertThat(pool.submit(()->verified(CHANGE,"REJECTED")).get(5,TimeUnit.SECONDS)).isEqualTo(initial);}
            finally{blocker.rollback();}
        }
        assertThat(audits(CHANGE)).isEqualTo(before+1);
        execute("update school set active=false where id='"+CHANGE+"'");
        call(get(path(CHANGE)),claims(ORIG,true,"synthetic@example.test"),null).andExpect(status().isNotFound());
        assertThat(audits(CHANGE)).isEqualTo(before+1);
    }

    private OffsetDateTime verified(UUID school,String outcome)throws Exception{
        var node=json.readTree(call(get(path(school)),claims(ORIG,true,"synthetic@example.test"),null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.outcome").value(outcome)).andReturn().getResponse().getContentAsString());
        var names=new ArrayList<String>();node.fieldNames().forEachRemaining(names::add);
        assertThat(names).containsExactlyInAnyOrder("outcome","submittedAt");
        return OffsetDateTime.parse(node.get("submittedAt").asText());
    }

    private void submit(String owner,UUID school)throws Exception{
        call(post(form(school)+"/applications"),claims(owner,true,"synthetic@example.test"),
            "{\"applicantName\":\"Synthetic learner\",\"answers\":{}}").andExpect(status().isOk());
    }
    private ResultActions call(MockHttpServletRequestBuilder req,RequestPostProcessor actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(actor));
    }
    private static RequestPostProcessor claims(String subject,boolean verified,String email){
        return jwt().jwt(j->{j.subject(subject).claim("email_verified",verified);if(email!=null)j.claim("email",email);});
    }
    private static UUID id(int n){return UUID.fromString("aa960000-0000-0000-0000-%012x".formatted(n));}
    private static String slug(UUID school){return "verified-status-"+school.toString().substring(34);}
    private static String form(UUID school){return "/api/v1/public/schools/"+slug(school)+"/admission-forms/exact-form";}
    private static String receipt(UUID school){return form(school)+"/my-application";}
    private static String path(UUID school){return receipt(school)+"/verified-status";}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long audits(UUID school)throws Exception{return scalar("select count(*) from audit_event where school_id='"+school+"'");}
    private static UUID caseId(UUID school)throws Exception{
        try(var c=db();var p=c.prepareStatement("select case_id from public_admission_submission where school_id=? and form_id=? and applicant_subject=?")){
            p.setObject(1,school);p.setObject(2,FORM);p.setString(3,ORIG);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getObject(1,UUID.class);}
        }
    }
}
