package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(PublicAdmissionAnswersCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class PublicAdmissionAnswersCurrentAuthorityTest {
    private static final String STAFF="synthetic-answer-reader",PEER="synthetic-answer-peer",UNGRANTED="synthetic-answer-ungranted";
    private static final UUID PIPELINE=id(1),FORM=id(2),ROLE=id(3),CASE=id(4),EMPTY=id(5),MANUAL=id(6);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture claims only");};}
    }

    @Test void exactSchoolCaseKeepsOriginalQuestionOrderAndOnlySelectedChoices()throws Exception{
        UUID school=seed(STAFF,"Day"),foreign=seed(PEER,"Boarding");
        String before=snapshot(school),foreignBefore=snapshot(foreign);
        assertAnswers(read(school,STAFF,CASE),List.of("Program choice","Program choice"),List.of("Day","Train"));
        assertAnswers(read(foreign,PEER,CASE),List.of("Program choice","Program choice"),List.of("Boarding","Train"));
        unavailable(read(school,PEER,CASE),403);
        unavailable(read(foreign,STAFF,CASE),403);
        unavailable(read(school,UNGRANTED,CASE),403);
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
    }

    @Test void recordedEmptySubmissionDiffersFromUnavailableManualOrUnknownCase()throws Exception{
        UUID school=seed(STAFF,"Day");
        String before=snapshot(school);
        assertAnswers(read(school,STAFF,EMPTY),List.of(),List.of());
        unavailable(read(school,STAFF,MANUAL),404);
        unavailable(read(school,STAFF,id(7)),404);
        unavailable(read(school,UNGRANTED,EMPTY),403);
        unavailable(read(school,UNGRANTED,id(7)),403);
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void lateGrantOrSchoolLossAfterActualSubmissionRelationWaitDiscardsProjection()throws Exception{
        for(String loss:List.of("grant","school")){
            UUID school=seed(STAFF,"Day"),foreign=seed(PEER,"Boarding");
            String before=snapshot(school),foreignBefore=snapshot(foreign);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                sql(blocker,"lock table public_admission_submission in access exclusive mode");
                long pid=scalar(blocker,"select pg_backend_pid()");
                var pending=pool.submit(()->read(school,STAFF,loss.equals("grant")?CASE:id(7)));
                try{
                    await(pid);
                    try(var independent=db()){
                        scope(independent,school);
                        if(loss.equals("grant"))
                            assertThat(sql(independent,"delete from role_permission where school_id=? and role_id=? and permission='admissions.read'",school,ROLE)).isOne();
                        else
                            assertThat(sql(independent,"update school set active=false where id=?",school)).isOne();
                        independent.commit();
                    }
                }finally{blocker.rollback();}
                unavailable(pending.get(30,TimeUnit.SECONDS),403);
            }
            unavailable(read(school,STAFF,CASE),403);
            unavailable(read(school,STAFF,id(7)),403);
            assertAnswers(read(foreign,PEER,CASE),List.of("Program choice","Program choice"),List.of("Boarding","Train"));
            assertThat(snapshot(school)).isEqualTo(before);
            assertThat(snapshot(foreign)).isEqualTo(foreignBefore);
            try(var c=db()){
                scope(c,school);
                if(loss.equals("grant"))
                    assertThat(scalar(c,"select count(*) from role_permission where school_id=? and role_id=? and permission='admissions.read'",school,ROLE)).isZero();
                else
                    assertThat(scalar(c,"select count(*) from school where id=? and active",school)).isZero();
            }
        }
    }

    private ResultActions read(UUID school,String actor,UUID admission)throws Exception{
        return mvc.perform(get("/api/v1/schools/"+school+"/admission-cases/"+admission+"/form-answers")
            .with(jwt().jwt(j->j.subject(actor))));
    }

    private void assertAnswers(ResultActions result,List<String> labels,List<String> values)throws Exception{
        var raw=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(raw.getHeader("Content-Range")).isNull();
        var rows=json.readTree(raw.getContentAsByteArray());
        assertThat(rows.isArray()).isTrue();
        assertThat(rows.size()).isEqualTo(labels.size());
        for(int i=0;i<labels.size();i++){
            var row=rows.get(i);var keys=new HashSet<String>();
            row.fieldNames().forEachRemaining(keys::add);
            assertThat(keys).isEqualTo(Set.of("label","selected"));
            assertThat(row.get("label").asText()).isEqualTo(labels.get(i));
            assertThat(row.get("selected").asText()).isEqualTo(values.get(i));
        }
    }

    private void unavailable(ResultActions result,int code)throws Exception{
        var raw=result.andExpect(status().is(code)).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON)).andReturn().getResponse();
        var problem=json.readTree(raw.getContentAsByteArray());
        assertThat(problem.get("status").asInt()).isEqualTo(code);
        assertThat(problem.has("label")).isFalse();assertThat(problem.has("selected")).isFalse();
        assertThat(raw.getContentAsString()).doesNotContain("Program choice","Boarding","Train","Synthetic applicant");
    }

    private static UUID seed(String reader,String choice)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            scope(c,school);
            sql(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values(?,?,'Synthetic answers school','#164E63','UTC','en-IN')",
                school,"answers-"+school);
            sql(c,"insert into school_membership(school_id,subject) values(?,?),(?,?)",school,reader,school,UNGRANTED);
            sql(c,"insert into school_role(school_id,id,label) values(?,?,'Synthetic answer role')",school,ROLE);
            sql(c,"insert into membership_role values(?,?,?)",school,reader,ROLE);
            sql(c,"insert into role_permission values(?,?,'admissions.read')",school,ROLE);
            sql(c,"insert into admission_pipeline(school_id,id,label) values(?,?,'Synthetic pipeline')",school,PIPELINE);
            sql(c,"""
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                    values(?,?,'new','Initial',true,'OPEN',0),(?,?,'admitted','Admitted',false,'ADMITTED',1)
                """,school,PIPELINE,school,PIPELINE);
            sql(c,"insert into admission_transition values(?,?,'new','admitted')",school,PIPELINE);
            sql(c,"""
                insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
                    values(?,?,?,'main-form','Synthetic form','Synthetic',cast(? as jsonb),false,0)
                """,school,FORM,PIPELINE,"""
                    [{"key":"program","label":"Program choice","required":false,"options":["Day","Boarding"]},
                     {"key":"optional","label":"Omitted optional","required":false,"options":["Yes","No"]},
                     {"key":"transport","label":"Program choice","required":false,"options":["Taxi","Train"]}]
                    """);
            for(var admission:List.of(CASE,EMPTY,MANUAL)){
                sql(c,"""
                    insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
                    values(?,?,?,?,'Synthetic applicant','new')
                    """,school,admission,PIPELINE,"SYN-"+admission.toString().substring(32));
                sql(c,"insert into admission_case_history(school_id,case_id,revision,actor_subject,next_stage) values(?,?,0,'synthetic-applicant','new')",
                    school,admission);
            }
            sql(c,"""
                insert into public_admission_submission(school_id,form_id,case_id,applicant_subject,answers)
                    values(?,?,?,'synthetic-applicant',cast(? as jsonb)),(?,?,?,'synthetic-empty-applicant','{}'::jsonb)
                """,school,FORM,CASE,"{\"transport\":\"Train\",\"program\":\""+choice+"\"}",school,FORM,EMPTY);
            c.commit();
        }
        return school;
    }

    private static String snapshot(UUID school)throws Exception{
        try(var c=db();var p=c.prepareStatement("""
            select md5(
              coalesce((select string_agg(row_to_json(c)::text,'|' order by c.id) from admission_case c where c.school_id=?),'')||'/'||
              coalesce((select string_agg(row_to_json(h)::text,'|' order by h.case_id,h.revision) from admission_case_history h where h.school_id=?),'')||'/'||
              coalesce((select string_agg(row_to_json(s)::text,'|' order by s.case_id) from public_admission_submission s where s.school_id=?),'')||'/'||
              coalesce((select string_agg(row_to_json(f)::text,'|' order by f.id) from public_admission_form f where f.school_id=?),'')||'/'||
              coalesce((select string_agg(row_to_json(a)::text,'|' order by a.id) from audit_event a where a.school_id=?),''))
            """)){
            scope(c,school);
            for(int i=1;i<=5;i++)p.setObject(i,school);
            try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();return rows.getString(1);}
        }
    }

    private static void await(long pid)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        try(var c=db()){
            while(System.nanoTime()<deadline){
                if(scalar(c,"select count(*) from pg_stat_activity where usename='edu_app' and wait_event_type='Lock' and cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike '%answer_point as materialized%'",pid)>0)return;
                Thread.sleep(25);
            }
        }
        throw new AssertionError("Expected exact submission-relation wait");
    }
    private static UUID id(long n){return new UUID(0xa683000000004000L,0x8000000000000000L+n);}
    private static long scalar(Connection c,String query,Object...args)throws Exception{
        try(var p=c.prepareStatement(query)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var r=p.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }
    private static int sql(Connection c,String query,Object...args)throws Exception{
        try(var p=c.prepareStatement(query)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            return p.executeUpdate();
        }
    }
    private static void scope(Connection c,UUID school)throws Exception{
        c.setAutoCommit(false);
        try(var p=c.prepareStatement("select set_config('eduverse.school_id',?,true)")){
            p.setString(1,school.toString());p.execute();
        }
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
