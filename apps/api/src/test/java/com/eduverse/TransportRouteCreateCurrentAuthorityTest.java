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

/** Isolated synthetic route metadata creation; no students, assignments, trips or provider operations. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(TransportRouteCreateCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class TransportRouteCreateCurrentAuthorityTest {
    static final String MANAGER="synthetic-route-create-manager",READER="synthetic-route-create-reader",
        ASSIGNED="synthetic-route-create-assigned",PEER="synthetic-route-create-peer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic route creation identities");};}}
    record Fixture(UUID school,UUID manageRole,String manager){
        String path(){return "/api/v1/schools/"+school+"/transport/routes";}
    }

    @Test void currentExactManagerCreatesOneNormalizedDraftAndOneAuditWithoutStops()throws Exception{
        var f=fixture(true,MANAGER);var peer=fixture(true,PEER);
        var response=create(f,MANAGER," new_01 "," Synthetic new route ").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        JsonNode saved=json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS)
            .readTree(response.getContentAsByteArray());
        UUID id=UUID.fromString(saved.get("id").asText());
        assertThat(id.version()).isEqualTo(4);
        assertThat(saved).isEqualTo(json.createObjectNode().put("id",id.toString()).put("code","NEW_01")
            .put("label","Synthetic new route").put("state","DRAFT").put("revision",0));
        mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(MANAGER))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.route.id").value(id.toString())).andExpect(jsonPath("$.route.state").value("DRAFT"))
            .andExpect(jsonPath("$.route.revision").value(0)).andExpect(jsonPath("$.stops.length()").value(0));
        create(f,MANAGER,"NEW_01","Duplicate synthetic route").andExpect(status().isConflict());
        try(var c=db()){
            assertThat(count(c,"select count(*) from transport_route where school_id=?",f.school())).isEqualTo(1);
            assertThat(count(c,"select count(*) from transport_stop where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='transport.route.created' and resource_id=? and target_resource_id is null",f.school(),MANAGER,id)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
        assertEmpty(peer);
    }

    @Test void readAssignedForeignAndDisabledAuthorityCannotCreateDraftOrAudit()throws Exception{
        var f=fixture(true,MANAGER);var peer=fixture(true,PEER);var disabled=fixture(false,MANAGER);
        for(String actor:new String[]{READER,ASSIGNED,PEER})
            create(f,actor,"DENIED","Synthetic denied route").andExpect(status().isForbidden());
        create(peer,MANAGER,"DENIED","Synthetic foreign route").andExpect(status().isForbidden());
        create(disabled,MANAGER,"DENIED","Synthetic disabled route").andExpect(status().isForbidden());
        assertEmpty(f);assertEmpty(peer);assertEmpty(disabled);
    }

    @Test void priorManagerWhoseGrantWasRemovedCannotCreateOrAudit()throws Exception{
        var f=fixture(true,MANAGER);
        try(var c=db()){
            exec(c,"delete from role_permission where school_id=? and role_id=? and permission='transport.routes.manage'",f.school(),f.manageRole());
        }
        create(f,MANAGER,"DENIED","Synthetic unavailable route").andExpect(status().isForbidden());
        assertEmpty(f);
    }

    private ResultActions create(Fixture f,String actor,String code,String name)throws Exception{
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsBytes(json.createObjectNode().put("code",code).put("label",name))));
    }
    private static Fixture fixture(boolean enabled,String manager)throws Exception{
        UUID school=UUID.randomUUID(),manage=UUID.randomUUID(),read=UUID.randomUUID(),assigned=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic route school','#164E63','UTC','en-IN',false)",school,"synthetic-route-create-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'transport',?,1)",school,enabled);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,manager,school,READER,school,ASSIGNED);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manage'),(?,?,'Synthetic read'),(?,?,'Synthetic assigned')",school,manage,school,read,school,assigned);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'transport.routes.manage'),(?,?,'transport.routes.read'),(?,?,'transport.routes.assigned')",school,manage,school,read,school,assigned);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?),(?,?,?)",school,manager,manage,school,READER,read,school,ASSIGNED,assigned);
            c.commit();return new Fixture(school,manage,manager);
        }
    }
    private static void assertEmpty(Fixture f)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from transport_route where school_id=?",f.school())).isZero();
            assertThat(count(c,"select count(*) from transport_stop where school_id=?",f.school())).isZero();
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
