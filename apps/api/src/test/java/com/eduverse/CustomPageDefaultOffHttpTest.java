package com.eduverse;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(CustomPageRuntimeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CustomPageDefaultOffHttpTest {
    private static final String SCHOOL="a131f002-8f27-4018-8000-000000000901",EVENT="a131f002-8f27-4018-8000-000000000902";
    private static final String PRIVATE="/api/v1/schools/"+SCHOOL+"/website/custom-pages/about";
    private static final String PUBLIC="/api/v1/public/schools/synthetic-custom-page-unknown/pages/about";
    @Autowired MockMvc mvc;
    @Test void defaultOffPrivateRoutesAndExactPublicMatcherAreNotActivated()throws Exception{
        var actor=jwt().jwt(j->j.subject("synthetic-disabled-custom-page"));
        mvc.perform(get(PRIVATE+"/draft").with(actor)).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(put(PRIVATE+"/draft").with(actor).contentType(MediaType.APPLICATION_JSON).content("""
            {"schemaVersion":1,"expectedRevision":0,"title":"Synthetic","blocks":[{"kind":"TEXT","heading":"About","body":"Synthetic text"}]}
            """)).andExpect(status().isNotFound());
        mvc.perform(get(PRIVATE+"/publication").with(actor)).andExpect(status().isNotFound());
        mvc.perform(get(PRIVATE+"/publication/review/publish").with(actor)).andExpect(status().isNotFound());
        mvc.perform(put(PRIVATE+"/publication/publish/"+EVENT).with(actor).contentType(MediaType.APPLICATION_JSON).content(
            "{\"expectedPublicationRevision\":0,\"expectedDraftRevision\":1}")).andExpect(status().isNotFound());
        mvc.perform(get(PRIVATE+"/publication/receipts/"+EVENT).param("action","publish")
            .param("expectedPublicationRevision","0").param("expectedDraftRevision","1").with(actor)).andExpect(status().isNotFound());
        mvc.perform(get(PUBLIC)).andExpect(status().isUnauthorized());
        mvc.perform(get(PUBLIC).with(actor)).andExpect(status().isNotFound());
        mvc.perform(get(PUBLIC.replace("/about","/academic-programs")).with(actor)).andExpect(status().isNotFound());
        mvc.perform(get(PRIVATE.replace("/about","/academic-programs")+"/draft").with(actor)).andExpect(status().isBadRequest());
    }
}

@SpringBootTest(properties={"eduverse.website.custom-pages.enabled=true","eduverse.website.custom-pages.public-enabled=true"})
@AutoConfigureMockMvc
@Import(CustomPageRuntimeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CustomPageExactPublicMatcherHttpTest {
    @Autowired MockMvc mvc;
    @Test void conditionalMatcherPermitsOnlyExactAnonymousGetAndNoOtherPathOrMethod()throws Exception{
        String root="/api/v1/public/schools/synthetic-custom-page-unknown";
        mvc.perform(get(root+"/pages/about")).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(root+"/pages/academic-programs")).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(root+"/pages/About")).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        mvc.perform(get(root+"/pages/about").param("preview","true")).andExpect(status().isBadRequest());
        mvc.perform(post(root+"/pages/about").contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isUnauthorized());
        mvc.perform(get(root+"/pages/about/extra")).andExpect(status().isUnauthorized());
        mvc.perform(get(root+"/homepage")).andExpect(status().isNotFound());
        mvc.perform(get(root+"/academic-programs")).andExpect(status().isNotFound());
    }
}
