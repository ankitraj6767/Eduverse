package com.eduverse;

import java.sql.DriverManager;
import java.util.UUID;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolDirectoryTest.TestJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolDirectoryTest {
    static final UUID A=UUID.fromString("ab100000-0000-4000-8000-000000000001");
    static final UUID B=UUID.fromString("ab100000-0000-4000-8000-000000000002");
    static final UUID ROLE=UUID.fromString("ab200000-0000-4000-8000-000000000001");
    static final UUID READER=UUID.fromString("ab200000-0000-4000-8000-000000000002");
    @Autowired MockMvc mvc;
    @Autowired JdbcTemplate app;
    @TestConfiguration(proxyBeanMethods=false)
    static class TestJwt {
        @Bean JwtDecoder decoder() {
            return token -> { throw new JwtException("Only injected test principals are allowed"); };
        }
    }

    @BeforeAll
    void fixture() throws Exception {
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),
            System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
            var s=c.createStatement()) {
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%s','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
                ('%s','willow-school','Willow School','#4C1D95','Europe/London','en-GB',false);
                insert into school_membership(school_id,subject) values ('%s','writer'),('%s','reader'),('%s','other');
                insert into school_role values ('%s','%s','Registrar'),('%s','%s','Reviewer');
                insert into role_permission values ('%s','%s','students.create'),('%s','%s','students.read'),('%s','%s','students.read');
                insert into membership_role values ('%s','writer','%s'),('%s','reader','%s');
                """.formatted(A,B,A,A,B,A,ROLE,A,READER,A,ROLE,A,ROLE,A,READER,A,ROLE,A,READER));
        }
    }

    @Test
    void publicBrandHasNoInternalIdAndDisabledSchoolIsHidden() throws Exception {
        mvc.perform(get("/api/v1/public/schools/cedar-school")).andExpect(status().isOk())
            .andExpect(jsonPath("$.brandColor").value("#164E63")).andExpect(jsonPath("$.id").doesNotExist());
        mvc.perform(get("/api/v1/public/schools/willow-school")).andExpect(status().isNotFound());
    }

    @Test
    void membershipsAreBasedOnVerifiedSubject() throws Exception {
        mvc.perform(get("/api/v1/me/schools")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/me/schools").with(jwt().jwt(j->j.subject("writer"))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(A.toString()));
    }

    @Test
    void createsAndListsOnlyInAuthorizedTenant() throws Exception {
        var auth=jwt().jwt(j->j.subject("writer"));
        var json="{\"studentNumber\":\"DEMO-01\",\"displayName\":\"  Synthetic Learner  \"}";
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(auth)
                .contentType(MediaType.APPLICATION_JSON).content(json))
            .andExpect(status().isCreated()).andExpect(jsonPath("$.displayName").value("Synthetic Learner"));
        mvc.perform(get("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("reader"))))
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].studentNumber").value("DEMO-01"));
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(auth)
                .contentType(MediaType.APPLICATION_JSON).content(json)).andExpect(status().isConflict());
        mvc.perform(get("/api/v1/schools/{id}/students",B).with(auth)).andExpect(status().isForbidden());
        mvc.perform(get("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("other"))))
            .andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("reader")))
                .contentType(MediaType.APPLICATION_JSON).content(json)).andExpect(status().isForbidden());
        assertThat(app.queryForObject("select count(*) from student",Long.class)).isZero();
    }

    @Test
    void invalidInputIsRejectedBeforeMutation() throws Exception {
        mvc.perform(post("/api/v1/schools/{id}/students",A).with(jwt().jwt(j->j.subject("writer")))
                .contentType(MediaType.APPLICATION_JSON).content("{\"studentNumber\":\"  \"}"))
            .andExpect(status().isBadRequest());
        mvc.perform(get("/api/v1/schools/{id}/students?limit=101",A).with(jwt().jwt(j->j.subject("writer"))))
            .andExpect(status().isBadRequest());
    }
}
