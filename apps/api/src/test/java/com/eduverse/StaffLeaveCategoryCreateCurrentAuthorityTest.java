package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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

/** Local synthetic configuration metadata only: no staff leave requests or approvals. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(StaffLeaveCategoryCreateCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffLeaveCategoryCreateCurrentAuthorityTest {
    private static final String CONFIG="synthetic-leave-category-config",REQUESTER="synthetic-leave-category-request",
        REVIEWER="synthetic-leave-category-review",PEER="synthetic-leave-category-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Only synthetic category principals");};}}
    record Fixture(UUID school,UUID configRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/staff-leave/categories";}
    }

    @Test void currentConfigurationManagerReceivesExactNormalizedEnabledCategoryAndOneAudit()throws Exception{
        var f=fixture(true,CONFIG);var peer=fixture(true,PEER);
        var response=create(f,CONFIG," new_01 "," Synthetic category ").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        JsonNode saved=json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS)
            .readTree(response.getContentAsByteArray());
        UUID id=UUID.fromString(saved.get("id").asText());
        assertThat(id.version()).isEqualTo(4);
        assertThat(saved).isEqualTo(json.createObjectNode().put("id",id.toString()).put("code","NEW_01")
            .put("label","Synthetic category").put("enabled",true).put("revision",0));
        var page=mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(CONFIG))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        assertThat(json.readTree(page.getContentAsByteArray())).isEqualTo(json.createArrayNode().add(saved));
        create(f,CONFIG,"NEW_01","Duplicate category").andExpect(status().isConflict());
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_leave_category where school_id=?",f.school())).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='leave.category.created' and resource_id=? and target_resource_id is null",f.school(),CONFIG,id)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
        assertEmpty(peer);
    }

    @Test void requesterReviewerForeignAndDisabledAuthorityCannotCreateConfiguration()throws Exception{
        var f=fixture(true,CONFIG);var peer=fixture(true,PEER);var disabled=fixture(false,CONFIG);
        for(String actor:new String[]{REQUESTER,REVIEWER,PEER})
            create(f,actor,"DENIED","Synthetic denied category").andExpect(status().isForbidden());
        create(peer,CONFIG,"DENIED","Synthetic foreign category").andExpect(status().isForbidden());
        create(disabled,CONFIG,"DENIED","Synthetic disabled category").andExpect(status().isForbidden());
        assertEmpty(f);assertEmpty(peer);assertEmpty(disabled);
    }

    @Test void removedConfigurationGrantBeforeRequestCannotCreateOrAudit()throws Exception{
        var f=fixture(true,CONFIG);
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id=? and permission='leave.categories.manage'",f.school(),f.configRole());
        }
        create(f,CONFIG,"DENIED","Synthetic unavailable category").andExpect(status().isForbidden());
        assertEmpty(f);
    }

    private ResultActions create(Fixture f,String actor,String code,String name)throws Exception{
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsBytes(json.createObjectNode().put("code",code).put("label",name))));
    }
    private static Fixture fixture(boolean enabled,String manager)throws Exception{
        UUID school=UUID.randomUUID(),config=UUID.randomUUID(),request=UUID.randomUUID(),review=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic leave school','#164E63','UTC','en-IN',false)",school,"synthetic-leave-cat-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'leave',?,1)",school,enabled);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,REQUESTER,school,REVIEWER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic configure'),(?,?,'Synthetic request'),(?,?,'Synthetic review')",school,config,school,request,school,review);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'leave.categories.manage'),(?,?,'leave.request'),(?,?,'leave.review')",school,config,school,request,school,review);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,config,school,REQUESTER,request,school,REVIEWER,review);
            c.commit();return new Fixture(school,config,manager);
        }
    }
    private static void assertEmpty(Fixture f)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_leave_category where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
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
