package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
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
@Import(ApplicantCancellationTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ApplicantCancellationTest {
    private static final UUID MAIN=id(1),OFF=id(2),ZERO=id(3),MULTI=id(4),RACE=id(5),ADMITTED=id(6),OTHER=id(7),WAIT=id(8);
    private static final UUID PIPELINE=id(10),FORM=id(11),ALT_FORM=id(12),STAFF_ROLE=id(13);
    private static final String APPLICANT="synthetic-current-applicant",PEER="synthetic-other-applicant",STAFF="synthetic-decision-staff";
    private static final String APPLICATION="""
        {"applicantName":"Synthetic applicant","answers":{"program":"Day"}}
        """;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only injected synthetic principals");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(MAIN,OFF,ZERO,MULTI,RACE,ADMITTED,OTHER,WAIT)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','%2$s','Synthetic cancellation school','#164E63','UTC','en-IN',true);
                insert into admission_pipeline(school_id,id,label) values('%1$s','%3$s','Synthetic pipeline');
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                    values('%1$s','%3$s','new','Initial',true,'OPEN',0),
                          ('%1$s','%3$s','admitted','Admitted',false,'ADMITTED',1);
                insert into admission_transition values('%1$s','%3$s','new','admitted');
                insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
                    values('%1$s','%4$s','%3$s','main-form','Synthetic form','Synthetic guidance',
                        '[{"key":"program","label":"Program","required":true,"options":["Day","Boarding"]}]',true,1),
                         ('%1$s','%5$s','%3$s','other-form','Synthetic other form','Synthetic guidance','[]',true,1);
                insert into school_membership(school_id,subject) values('%1$s','%6$s');
                insert into school_role(school_id,id,label) values('%1$s','%7$s','Synthetic decision role');
                insert into membership_role values('%1$s','%6$s','%7$s');
                insert into role_permission values('%1$s','%7$s','admissions.read'),('%1$s','%7$s','admissions.transition'),
                    ('%1$s','%7$s','admissions.decide'),('%1$s','%7$s','admissions.enroll'),
                    ('%1$s','%7$s','students.create'),('%1$s','%7$s','students.read');
                """.formatted(school,slug(school),PIPELINE,FORM,ALT_FORM,STAFF,STAFF_ROLE));
            if(!school.equals(OFF))execute("insert into school_module_setting(school_id,module_key,enabled,revision)"
                +" values('%s','applicant_cancellation',true,1)".formatted(school));
            if(!school.equals(ZERO)) terminalEdge(school,"withdrawn",2);
            if(school.equals(MULTI)) terminalEdge(school,"withdrawn-alt",3);
            if(!school.equals(OTHER))req(post(form(school)+"/applications"),op(APPLICANT,true),APPLICATION)
                .andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("OPEN"));
        }
    }

    @Test
    void scopeStrictRevisionAndClosedFormOwnCancellationKeepsCustodyAndReceipt()throws Exception {
        var route=cancel(MAIN);
        mvc.perform(get(route)).andExpect(status().isUnauthorized());
        mvc.perform(put(route).contentType(MediaType.APPLICATION_JSON).content(rev(0))).andExpect(status().isUnauthorized());
        req(get(route),op(APPLICANT,false),null).andExpect(status().isForbidden());
        req(put(route),op(APPLICANT,false),rev(0)).andExpect(status().isForbidden());
        req(get(route),op(PEER,true),null).andExpect(status().isNotFound());
        req(put(route),op(PEER,true),rev(0)).andExpect(status().isNotFound());
        req(get(cancel(OTHER)),op(APPLICANT,true),null).andExpect(status().isNotFound());
        req(get(route.replace("main-form","other-form")),op(APPLICANT,true),null).andExpect(status().isNotFound());
        req(get(cancel(OFF)),op(APPLICANT,true),null).andExpect(status().isForbidden());
        req(get(cancel(OFF)),op(PEER,true),null).andExpect(status().isNotFound());
        req(put(cancel(OFF)),op(APPLICANT,true),rev(0)).andExpect(status().isForbidden());
        for(String invalid:List.of("{}", "[]","null","{\"expectedRevision\":\"0\"}","{\"expectedRevision\":0.0}",
            "{\"expectedRevision\":1,\"expectedRevision\":0}","{\"expectedRevision\":0,\"expectedRevision\":0}",
            "{\"expectedRevision\":0,\"targetStage\":\"withdrawn\"}",rev(0)+" {}","{\"expectedRevision\":9007199254740991}"))
            req(put(route),op(APPLICANT,true),invalid).andExpect(status().isBadRequest());
        assertThat(audits(MAIN)).isZero();

        var cid=caseId(MAIN);
        var doc=id(22);
        execute("""
            insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state)
            values('%1$s','%2$s','%3$s','Synthetic custody','staging/%3$s','synthetic-version',repeat('a',64),12,'QUARANTINED');
            insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
            values('%1$s','%3$s','synthetic-scan','synthetic-version',repeat('a',64),'FAILED');
            update public_admission_form set enabled=false,revision=revision+1 where school_id='%1$s' and id='%4$s';
            update school set public_enabled=false where id='%1$s';
            """.formatted(MAIN,cid,doc,FORM));
        mvc.perform(get(form(MAIN))).andExpect(status().isNotFound());
        req(post(form(MAIN)+"/applications"),op(APPLICANT,true),APPLICATION).andExpect(status().isNotFound());
        var context=req(get(route),op(APPLICANT,true),null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.outcome").value("OPEN")).andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.canCancel").value(true));
        assertFields(context,"outcome","revision","canCancel");
        req(put(route),op(APPLICANT,true),rev(1)).andExpect(status().isConflict());
        var receipt=req(put(route),op(APPLICANT,true),rev(0)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.outcome").value("WITHDRAWN")).andExpect(jsonPath("$.revision").value(1));
        assertFields(receipt,"outcome","revision");
        req(put(route),op(APPLICANT,true),rev(0)).andExpect(status().isConflict());
        req(put(route),op(APPLICANT,true),rev(1)).andExpect(status().isConflict());
        req(get(route),op(APPLICANT,true),null).andExpect(status().isOk()).andExpect(jsonPath("$.canCancel").value(false));
        req(get(form(MAIN)+"/my-application"),op(APPLICANT,true),null).andExpect(status().isOk())
            .andExpect(jsonPath("$.outcome").value("WITHDRAWN"));
        req(get(staff(MAIN,cid)+"/form-answers"),op(STAFF,true),null).andExpect(status().isOk()).andExpect(jsonPath("$[0].selected").value("Day"));
        req(post(staff(MAIN,cid)+"/moves"),op(STAFF,true),move(1)).andExpect(status().isUnprocessableEntity());
        req(put(staff(MAIN,cid)+"/enrollment"),op(STAFF,true),enrollment(1)).andExpect(status().isUnprocessableEntity());
        assertThat(scalar("select count(*) from admission_case_history where school_id='"+MAIN+"' and case_id='"+cid+"'")).isEqualTo(2);
        assertThat(scalar("select count(*) from admission_document where school_id='"+MAIN+"' and id='"+doc+"' and state='QUARANTINED'")).isOne();
        assertThat(scalar("select count(*) from admission_document_verdict where school_id='"+MAIN+"' and document_id='"+doc+"' and verdict='FAILED'")).isOne();
        assertThat(audits(MAIN)).isOne();
        execute("update public_admission_form set enabled=true where school_id='"+MAIN+"' and id='"+FORM+"'; update school set public_enabled=true where id='"+MAIN+"'");
        req(post(form(MAIN)+"/applications"),op(APPLICANT,true),APPLICATION).andExpect(status().isOk())
            .andExpect(jsonPath("$.outcome").value("WITHDRAWN"));
        assertThat(scalar("select count(*) from public_admission_submission where school_id='"+MAIN+"'")).isOne();
    }

    @Test
    void zeroOrMultipleDirectTerminalEdgesAreIneligibleWithNoAudit()throws Exception{
        for(var school:List.of(ZERO,MULTI)){
            req(get(cancel(school)),op(APPLICANT,true),null).andExpect(status().isOk())
                .andExpect(jsonPath("$.outcome").value("OPEN")).andExpect(jsonPath("$.canCancel").value(false));
            req(put(cancel(school)),op(APPLICANT,true),rev(0)).andExpect(status().isConflict());
            assertThat(audits(school)).isZero();
            assertThat(scalar("select count(*) from admission_case_history where school_id='"+school+"'")).isOne();
        }
    }

    @Test
    void concurrentStaffDecisionAndOriginalApplicantCancelAcceptOnlyOneExactRevision()throws Exception{
        var cid=caseId(RACE);
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var applicant=pool.submit(()->{await(go);return statusOf(req(put(cancel(RACE)),op(APPLICANT,true),rev(0)));});
            var staff=pool.submit(()->{await(go);return statusOf(req(post(staff(RACE,cid)+"/moves"),op(STAFF,true),move(0)));});
            go.countDown();
            var applicantCode=applicant.get(12,TimeUnit.SECONDS);
            var decisionCode=staff.get(12,TimeUnit.SECONDS);
            assertThat(List.of(applicantCode,decisionCode)).containsExactlyInAnyOrder(200,409);
            var expectedOutcome=applicantCode==200?"WITHDRAWN":"ADMITTED";
            req(get(cancel(RACE)),op(APPLICANT,true),null).andExpect(status().isOk())
                .andExpect(jsonPath("$.outcome").value(expectedOutcome)).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.canCancel").value(false));
            req(put(staff(RACE,cid)+"/enrollment"),op(STAFF,true),enrollment(1))
                .andExpect(decisionCode==200?status().isOk():status().isUnprocessableEntity());
            assertThat(audits(RACE)).isEqualTo(applicantCode==200?1:0);
            assertThat(scalar("select count(*) from admission_case_history where school_id='"+RACE+"' and revision=1")).isOne();
            assertThat(scalar("select count(*) from admission_enrollment where school_id='"+RACE+"'")).isEqualTo(decisionCode==200?1:0);
        }
    }

    @Test
    void existingEnrolledApplicationCannotCancelOrChangeStudent()throws Exception {
        var cid=caseId(ADMITTED);
        req(post(staff(ADMITTED,cid)+"/moves"),op(STAFF,true),move(0)).andExpect(status().isOk());
        req(put(staff(ADMITTED,cid)+"/enrollment"),op(STAFF,true),enrollment(1)).andExpect(status().isOk());
        req(get(cancel(ADMITTED)),op(APPLICANT,true),null).andExpect(status().isOk())
            .andExpect(jsonPath("$.outcome").value("ADMITTED")).andExpect(jsonPath("$.canCancel").value(false));
        req(put(cancel(ADMITTED)),op(APPLICANT,true),rev(1)).andExpect(status().isConflict());
        assertThat(scalar("select count(*) from admission_enrollment where school_id='"+ADMITTED+"' and case_id='"+cid+"'")).isOne();
        assertThat(audits(ADMITTED)).isZero();
    }

    @Test
    void verifiedCancellationRechecksDisabledModuleAfterActualWait()throws Exception{
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var p=blocker.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
                p.setString(1,"eduverse:school-module:"+WAIT+":applicant_cancellation");
                p.executeQuery().close();
            }
            var pending=pool.submit(()->statusOf(req(put(cancel(WAIT)),op(APPLICANT,true),rev(0))));
            try{
                var end=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<end&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                          and wait_event_type='Lock' and query ilike '%module_lock%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                try(var s=blocker.createStatement()){
                    s.execute("update school_module_setting set enabled=false where school_id='"+WAIT+"' and module_key='applicant_cancellation'");
                }
            }finally{blocker.commit();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        assertThat(audits(WAIT)).isZero();
        req(get(form(WAIT)+"/my-application"),op(APPLICANT,true),null).andExpect(status().isOk())
            .andExpect(jsonPath("$.outcome").value("OPEN"));
    }

    private void assertFields(ResultActions result,String... expected)throws Exception{
        var node=json.readTree(result.andReturn().getResponse().getContentAsString());
        var fields=new ArrayList<String>();node.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder(expected);
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor op(String subject,boolean verified){
        // Intentionally the same email for exact-owner and peer: subject controls ownership.
        return jwt().jwt(j->j.subject(subject).claim("email","synthetic@example.test").claim("email_verified",verified));
    }
    private ResultActions req(MockHttpServletRequestBuilder r,org.springframework.test.web.servlet.request.RequestPostProcessor actor,String body)
            throws Exception {
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(actor));
    }
    private static String rev(long r){return "{\"expectedRevision\":"+r+"}";}
    private static String enrollment(long r){return "{\"studentNumber\":\"SYN-ONLY\",\"expectedRevision\":"+r+"}";}
    private static String move(long r){return "{\"targetStage\":\"admitted\",\"expectedRevision\":"+r+"}";}
    private static void await(CountDownLatch latch)throws Exception{if(!latch.await(6,TimeUnit.SECONDS))throw new AssertionError("fixture gate");}
    private static int statusOf(ResultActions r)throws Exception{return r.andReturn().getResponse().getStatus();}
    private static String slug(UUID school){return "cancel-"+school.toString().substring(34);}
    private static String form(UUID school){return "/api/v1/public/schools/"+slug(school)+"/admission-forms/main-form";}
    private static String cancel(UUID school){return form(school)+"/my-application/cancellation";}
    private static String staff(UUID school,UUID admission){return "/api/v1/schools/"+school+"/admission-cases/"+admission;}
    private static UUID id(int n){return UUID.fromString("aa950000-0000-0000-0000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static UUID caseId(UUID school)throws Exception{
        try(var c=db();var q=c.prepareStatement("select case_id from public_admission_submission where school_id=? and form_id=? and applicant_subject=?")){
            q.setObject(1,school);q.setObject(2,FORM);q.setString(3,APPLICANT);
            try(var rows=q.executeQuery()){assertThat(rows.next()).isTrue();return rows.getObject(1,UUID.class);}
        }
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long audits(UUID school)throws Exception{
        return scalar("select count(*) from audit_event where school_id='"+school+"' and action='admissions.application.cancelled'");
    }
    private static void terminalEdge(UUID school,String key,int order)throws Exception{
        execute("""
            insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
              values('%1$s','%2$s','%3$s','Synthetic terminal',false,'WITHDRAWN',%4$d);
            insert into admission_transition values('%1$s','%2$s','new','%3$s');
            """.formatted(school,PIPELINE,key,order));
    }
}
