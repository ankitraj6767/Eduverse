package com.eduverse;

import java.sql.Connection;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolWorkspaceAppearanceTest.TestJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolWorkspaceAppearanceTest {
    private static final UUID A=id(1),B=id(2),FOREIGN=id(3),INACTIVE=id(4),CHANGED=id(5),REVOKED=id(6),MISSING=id(7);
    private static final String MEMBER="workspace-appearance-synthetic-member";
    private static final String ADMIN="workspace-appearance-synthetic-admin";
    private static final String PATH="/api/v1/schools/{school}/workspace-appearance";
    private static final String PRIVATE="no-store, private";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class TestJwt {
        @Bean JwtDecoder decoder() {
            return token->{ throw new JwtException("Only synthetic test principals are injected"); };
        }
    }

    @BeforeAll
    void establishExactSchools() throws Exception {
        try(var owner=owner();
            var school=owner.prepareStatement("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled,active)
                values(?,?,'Synthetic appearance school',?,'Asia/Kolkata','en-IN',?,?)
                """);
            var membership=owner.prepareStatement("insert into school_membership(school_id,subject,active) values(?,?,?)");
            var role=owner.prepareStatement("insert into school_role(school_id,id,label) values(?,?,'Appearance test brand editor')");
            var grant=owner.prepareStatement("insert into role_permission(school_id,role_id,permission) values(?,?,'schools.brand.configure')");
            var assign=owner.prepareStatement("insert into membership_role(school_id,subject,role_id) values(?,?,?)")) {
            int n=0;
            for(var row:List.of(
                new Seed(A,"#a26B15",false,true),
                new Seed(B,"#3140DE",true,true),
                new Seed(FOREIGN,"#F1F2A0",true,true),
                new Seed(INACTIVE,"#505960",true,false),
                new Seed(CHANGED,"#152d88",false,true),
                new Seed(REVOKED,"#000000",false,true)
            )) {
                school.setObject(1,row.id());school.setString(2,"synthetic-appearance-"+(++n));
                school.setString(3,row.accent());school.setBoolean(4,row.publicSite());school.setBoolean(5,row.active());
                school.executeUpdate();
                if(!row.id().equals(FOREIGN)) {
                    membership.setObject(1,row.id());membership.setString(2,MEMBER);membership.setBoolean(3,true);
                    membership.executeUpdate();
                }
            }
            membership.setObject(1,CHANGED);membership.setString(2,ADMIN);membership.setBoolean(3,true);
            membership.executeUpdate();
            UUID roleId=id(10);
            role.setObject(1,CHANGED);role.setObject(2,roleId);role.executeUpdate();
            grant.setObject(1,CHANGED);grant.setObject(2,roleId);grant.executeUpdate();
            assign.setObject(1,CHANGED);assign.setString(2,ADMIN);assign.setObject(3,roleId);assign.executeUpdate();
        }
    }

    @Test
    void activeMemberWithoutRolesReadsOnlyTheExactCommittedAccent() throws Exception {
        assertThat(auds(A)).isZero();
        assertThat(auds(B)).isZero();
        accent(readAppearance(A,MEMBER),"#a26B15",A);
        accent(readAppearance(B,MEMBER),"#3140DE",B);
        accent(mvc.perform(get(PATH,A).with(jwt().jwt(j->j.subject(MEMBER))).param("schoolId",B.toString())),"#a26B15",A);
        mvc.perform(get("/api/v1/public/schools/synthetic-appearance-1")).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/public/schools/synthetic-appearance-2")).andExpect(status().isOk());
        mvc.perform(get("/api/v1/schools/{school}/branding",A).with(jwt().jwt(j->j.subject(MEMBER))))
            .andExpect(status().isForbidden());
        assertThat(auds(A)).isZero();
        assertThat(auds(B)).isZero();
    }

    @Test
    void deniedOrUnavailableSchoolIsIndistinguishableAndNeverReturnsAFallbackAccent() throws Exception {
        for(UUID denied:List.of(FOREIGN,INACTIVE,MISSING))expectUnavailable(denied,MEMBER);
        expectUnavailable(A,ADMIN); // Branding rights in another school do not establish membership here.
        for(UUID school:List.of(A,FOREIGN,MISSING)) {
            mvc.perform(get(PATH,school)).andExpect(status().isUnauthorized())
                .andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")));
        }
        for(String malformed:List.of("not-a-school-id","1-1-1-1-1",A.toString().toUpperCase(java.util.Locale.ROOT))) {
            mvc.perform(get(PATH,malformed).with(jwt().jwt(j->j.subject(MEMBER))))
                .andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control",PRIVATE))
                .andExpect(content().string(""));
        }
    }

    @Test
    void membershipRevocationHidesPreviouslyReadAccentWhileOtherSchoolRemainsAccessible() throws Exception {
        accent(readAppearance(REVOKED,MEMBER),"#000000",REVOKED);
        try(var owner=owner();
            var revoke=owner.prepareStatement("update school_membership set active=false where school_id=? and subject=?")) {
            revoke.setObject(1,REVOKED);revoke.setString(2,MEMBER);
            assertThat(revoke.executeUpdate()).isEqualTo(1);
        }
        expectUnavailable(REVOKED,MEMBER);
        accent(readAppearance(B,MEMBER),"#3140DE",B);
        assertThat(auds(REVOKED)).isZero();
    }

    @Test
    void onlyCommittedBrandChangesAreObservedEvenWhilePublicProfileIsOff() throws Exception {
        accent(readAppearance(CHANGED,MEMBER),"#152d88",CHANGED);
        String payload="""
            {"displayName":"Synthetic appearance school","brandColor":"#feBC98","timezone":"Asia/Kolkata",
             "locale":"en-IN","publicEnabled":false,"expectedRevision":0}
            """;
        String brand="/api/v1/schools/{school}/branding";
        mvc.perform(put(brand,CHANGED).with(jwt().jwt(j->j.subject(MEMBER)))
            .contentType(MediaType.APPLICATION_JSON).content(payload)).andExpect(status().isForbidden());
        mvc.perform(put(brand,CHANGED).with(jwt().jwt(j->j.subject(ADMIN)))
            .contentType(MediaType.APPLICATION_JSON).content(payload.replace("#feBC98","red")))
            .andExpect(status().isBadRequest());
        accent(readAppearance(CHANGED,MEMBER),"#152d88",CHANGED);
        mvc.perform(put(brand,CHANGED).with(jwt().jwt(j->j.subject(ADMIN)))
            .contentType(MediaType.APPLICATION_JSON).content(payload)).andExpect(status().isOk());
        mvc.perform(put(brand,CHANGED).with(jwt().jwt(j->j.subject(ADMIN)))
            .contentType(MediaType.APPLICATION_JSON).content(payload.replace("#feBC98","#101020")))
            .andExpect(status().isConflict());
        accent(readAppearance(CHANGED,MEMBER),"#feBC98",CHANGED);
        accent(readAppearance(A,MEMBER),"#a26B15",A);
        mvc.perform(get("/api/v1/public/schools/synthetic-appearance-5")).andExpect(status().isNotFound());
        assertThat(auds(CHANGED)).isEqualTo(1);
    }

    private ResultActions readAppearance(UUID school,String actor) throws Exception {
        return mvc.perform(get(PATH,school).with(jwt().jwt(j->j.subject(actor))));
    }

    private void expectUnavailable(UUID school,String actor) throws Exception {
        readAppearance(school,actor).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control",PRIVATE))
            .andExpect(content().string(""));
    }

    private static void accent(ResultActions response,String accent,UUID school) throws Exception {
        response.andExpect(status().isOk()).andExpect(header().string("Cache-Control",PRIVATE))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.length()").value(3)).andExpect(jsonPath("$.schoolId").value(school.toString()))
            .andExpect(jsonPath("$.schemaVersion").value(1)).andExpect(jsonPath("$.accent").value(accent));
    }

    private static Connection owner() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
            System.getenv("EDU_MIGRATION_PASSWORD"));
    }

    private static long auds(UUID school) throws Exception {
        try(var owner=owner();var stmt=owner.prepareStatement("select count(*) from audit_event where school_id=?")) {
            stmt.setObject(1,school);
            try(var rows=stmt.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }

    private static UUID id(int n){ return UUID.fromString("b1170000-0000-4000-8000-"+String.format(java.util.Locale.ROOT,"%012d",n)); }
    private record Seed(UUID id,String accent,boolean publicSite,boolean active) {}
}
