package com.eduverse;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** The normal application has no withdrawal lifecycle route or controller. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(WithdrawalLifecycleRoutesDisabledTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalLifecycleRoutesDisabledTest {
    @Autowired ApplicationContext context;
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic claims only");};}
    }
    @Test void disabledByDefaultEvenForAnAuthenticatedExactPath()throws Exception{
        assertThat(context.getBeansOfType(SchoolWithdrawalLifecycle.class)).isEmpty();
        String school=UUID.randomUUID().toString(),student=UUID.randomUUID().toString(),year=UUID.randomUUID().toString(),
            clazz=UUID.randomUUID().toString(),intent=UUID.randomUUID().toString();
        for(String path:new String[]{"/api/v1/schools/"+school+"/students/"+student+"/withdrawal-intents",
                "/api/v1/schools/"+school+"/academic-years/"+year+"/classes/"+clazz+"/students/"+student+"/withdrawal-intents"}){
            mvc.perform(post(path).with(jwt().jwt(j->j.subject("synthetic-disabled-withdrawal")))
                .contentType(MediaType.APPLICATION_JSON).content("{\"effectiveOn\":\"2031-03-10\"}")).andExpect(status().isNotFound());
            mvc.perform(get(path+"/"+intent+"/review").with(jwt().jwt(j->j.subject("synthetic-disabled-withdrawal"))))
                .andExpect(status().isNotFound());
            for(String recovery:new String[]{"/current","/draft-availability","/review-availability","/"+intent+"/approval/1"})
                mvc.perform(get(path+recovery).with(jwt().jwt(j->j.subject("synthetic-disabled-withdrawal"))))
                    .andExpect(status().isNotFound());
        }
    }
}
