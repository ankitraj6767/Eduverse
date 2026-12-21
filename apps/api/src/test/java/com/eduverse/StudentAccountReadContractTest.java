package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class StudentAccountReadContractTest {
    private static final UUID SCHOOL=new UUID(0,1), STUDENT=new UUID(0,2);
    private static final String ACTOR="synthetic-account-staff", LEARNER="Synthetic learner";
    private static final String BASE="/api/v1/schools/"+SCHOOL;
    private static final OffsetDateTime LINKED=OffsetDateTime.parse("2026-12-01T00:00:00Z");
    private final StudentAccountService service=new StudentAccountService(null,null){
        @Override MyStudent me(String actor,UUID school){
            assertEquals(List.of(ACTOR,SCHOOL),List.of(actor,school));
            return new MyStudent(LEARNER);
        }
        @Override StudentAccountLink get(String actor,UUID school,UUID student){
            assertEquals(List.of(ACTOR,SCHOOL,STUDENT),List.of(actor,school,student));
            return new StudentAccountLink("synthetic-student-subject",LINKED,true);
        }
    };
    private final org.springframework.test.web.servlet.MockMvc mvc=MockMvcBuilders
        .standaloneSetup(new StudentAccounts(service,null))
        .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

    @BeforeEach void authenticate(){
        var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
        SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
    }

    @AfterEach void clearAuthentication(){SecurityContextHolder.clearContext();}

    @Test void selfAndStaffAccountReadsAreNotStoredAndKeepTheirSeparateScope()throws Exception{
        mvc.perform(get(BASE+"/my-student")).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.displayName").value(LEARNER)).andExpect(jsonPath("$.subject").doesNotExist());
        mvc.perform(get(BASE+"/students/"+STUDENT+"/account")).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.subject").value("synthetic-student-subject"))
            .andExpect(jsonPath("$.active").value(true)).andExpect(jsonPath("$.displayName").doesNotExist());
    }
}
