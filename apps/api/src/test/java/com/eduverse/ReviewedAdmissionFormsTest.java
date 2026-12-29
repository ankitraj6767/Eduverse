package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ReviewedAdmissionFormsTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReviewedAdmissionFormsTest {
    static final String MANAGER="synthetic-form-manager",READER="synthetic-form-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}}
    record Fixture(UUID school,UUID pipeline,UUID role){
        String path(){return "/api/v1/schools/"+school+"/admission-forms/reviewed-drafts";}
        String body(){return "{\"pipelineId\":\""+pipeline+"\",\"formKey\":\"synthetic-intake\",\"title\":\"Synthetic intake\","
            +"\"guidance\":\"Select one option\",\"questions\":[{\"key\":\"option\",\"label\":\"Choose an option\","
            +"\"required\":true,\"options\":[\"One\",\"Two\"]}]}";}
    }

    @Test void exactClosedDraftCreationAndKnownPointOnlyWithOriginalConfigureGrant()throws Exception{
        var f=fixture();var peer=fixture();
        var response=create(f,MANAGER,f.body()).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        var saved=json.readTree(response.getContentAsByteArray());var id=UUID.fromString(saved.get("id").asText());
        assertThat(id.version()).isEqualTo(4);
        var expected=(com.fasterxml.jackson.databind.node.ObjectNode)json.readTree(f.body());
        expected.put("id",id.toString()).put("enabled",false).put("revision",0);
        assertThat(saved).isEqualTo(expected);
        var checked=mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(json.readTree(checked.getContentAsByteArray())).isEqualTo(saved);
        mvc.perform(get(peer.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isForbidden());
        create(f,MANAGER,f.body()).andExpect(status().isConflict());
        try(var c=db()){
            assertThat(count(c,"select count(*) from public_admission_form where school_id=? and id=? and not enabled and revision=0",f.school(),id)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='admissions.form.created'",f.school(),id,MANAGER)).isOne();
        }
        assertCounts(f,1,1);assertCounts(peer,0,0);
    }

    @Test void emptyDraftAndOrderedOptionalQuestionsRoundTripExactly()throws Exception{
        var f=fixture();
        var empty=(com.fasterxml.jackson.databind.node.ObjectNode)json.readTree(f.body());
        empty.put("formKey","synthetic-empty").put("guidance","");
        empty.putArray("questions");
        var ordered=(com.fasterxml.jackson.databind.node.ObjectNode)json.readTree(f.body());
        ordered.put("formKey","synthetic-ordered");
        var questions=ordered.putArray("questions");
        var first=questions.addObject().put("key","second").put("label","Second preference").put("required",false);
        first.putArray("options").add("Two").add("One");
        var second=questions.addObject().put("key","first").put("label","First preference").put("required",true);
        second.putArray("options").add("Three").add("One").add("Two");
        for(var input:java.util.List.of(empty,ordered)){
            var response=create(f,MANAGER,json.writeValueAsString(input)).andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
            var saved=json.readTree(response.getContentAsByteArray());
            var id=UUID.fromString(saved.get("id").asText());
            assertThat(id.version()).isEqualTo(4);
            var expected=input.deepCopy().put("id",id.toString()).put("enabled",false).put("revision",0);
            assertThat(saved).isEqualTo(expected);
            var point=mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
            assertThat(json.readTree(point.getContentAsByteArray())).isEqualTo(expected);
        }
        assertCounts(f,2,2);
    }

    @Test void exactInputAndCurrentScopeRejectWithoutNewRows()throws Exception{
        var f=fixture();var peer=fixture();
        for(String invalid:new String[]{
            f.body().replace("\"required\":true","\"required\":\"true\""),
            f.body().replace("\"title\":\"Synthetic intake\"","\"title\":\"Other\",\"title\":\"Synthetic intake\""),
            f.body().replace("\"options\":[\"One\",\"Two\"]","\"options\":[\"One\",\"One\"]"),
            f.body().replace("\"title\":\"Synthetic intake\"","\"title\":\" Synthetic intake\""),
            f.body().replace("\"guidance\":\"Select one option\"","\"enabled\":true,\"guidance\":\"Select one option\"")
        })create(f,MANAGER,invalid).andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
        create(f,READER,f.body()).andExpect(status().isForbidden());
        create(f,MANAGER,f.body().replace(f.pipeline().toString(),peer.pipeline().toString())).andExpect(status().isNotFound());
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='admissions.configure'",f.school(),f.role());}
        create(f,MANAGER,f.body()).andExpect(status().isForbidden());
        assertCounts(f,0,0);assertCounts(peer,0,0);
    }

    @Test void changedStoredRevisionOrLostConfigureAuthorityCannotReturnDraftPoint()throws Exception{
        var f=fixture();
        var response=create(f,MANAGER,f.body()).andExpect(status().isCreated()).andReturn().getResponse();
        var id=UUID.fromString(json.readTree(response.getContentAsByteArray()).get("id").asText());
        try(var c=db()){exec(c,"update public_admission_form set revision=1 where school_id=? and id=?",f.school(),id);}
        mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='admissions.configure'",f.school(),f.role());}
        mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
            .andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"));
        assertCounts(f,1,1);
    }

    private ResultActions create(Fixture f,String actor,String body)throws Exception{
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static Fixture fixture()throws Exception{
        var school=UUID.randomUUID();var pipeline=UUID.randomUUID();var role=UUID.randomUUID();var reader=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic form school','#164E63','UTC','en-IN',false)",school,"synthetic-form-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,MANAGER,school,READER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic configure'),(?,?,'Synthetic read')",school,role,school,reader);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'admissions.configure'),(?,?,'admissions.read')",school,role,school,reader);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,MANAGER,role,school,READER,reader);
            exec(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic pipeline')",school,pipeline);
            exec(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values (?,?,'entry','Entry',true,'OPEN',0)",school,pipeline);
            c.commit();
        }
        return new Fixture(school,pipeline,role);
    }
    private static void assertCounts(Fixture f,long forms,long audits)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from public_admission_form where school_id=?",f.school())).isEqualTo(forms);
            assertThat(count(c,"select count(*) from public_admission_submission where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from admission_case where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(audits);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
