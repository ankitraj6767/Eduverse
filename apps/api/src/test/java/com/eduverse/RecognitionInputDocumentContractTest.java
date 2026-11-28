package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class RecognitionInputDocumentContractTest {
    private static final UUID SCHOOL=new UUID(0,1),STUDENT=new UUID(0,2),YEAR=new UUID(0,3),RECORD=new UUID(0,4);
    private static final String ACTOR="synthetic-recognition-staff",TITLE="शिक्षा कला";
    private static final String ROOT="/api/v1/schools/"+SCHOOL+"/students/"+STUDENT+"/recognition";
    private static final String DRAFT="""
        {"academicYearId":"%s","kind":"ARTS","title":"%s"}
        """.formatted(YEAR,TITLE);
    private static final String RELEASE="{\"state\":\"RELEASED\",\"expectedRevision\":1}";

    @Test void aCompleteSecondObjectOrScalarIsNotPartOfEitherStandaloneCommand() {
        assertAll(
            () -> rejected(false,DRAFT+" {\"title\":\"Different review\"}"),
            () -> rejected(true,RELEASE+" {\"state\":\"WITHDRAWN\",\"expectedRevision\":2}"),
            () -> rejected(false,DRAFT+" true"),
            () -> rejected(true,RELEASE+" []"));
    }

    @Test void oneObjectWithTrailingWhitespaceStillReachesTheSameExactCommand() throws Exception {
        var fixture=new Fixture();
        fixture.request(false,DRAFT+" \r\n\t").andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"));
        fixture.request(true,RELEASE+" \r\n\t").andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
        assertEquals(List.of(List.of(ACTOR,SCHOOL,STUDENT,YEAR,"ARTS",TITLE),
            List.of(ACTOR,SCHOOL,STUDENT,RECORD,"RELEASED",1L)),fixture.calls);
    }

    @Test void existingFieldValidationAndAuthorizedCommandStatusesAreUnchanged() throws Exception {
        assertAll(
            () -> rejected(false,DRAFT.replace("}",",\"extra\":1}")),
            () -> rejected(false,DRAFT.replace("}",",\"title\":\"duplicate\"}")),
            () -> rejected(true,RELEASE.replace(":1",":1.5")));
        var denied=new Fixture();
        denied.allowed=false;
        denied.request(true,RELEASE).andExpect(status().isForbidden());
        assertEquals(List.of(List.of(ACTOR,SCHOOL,STUDENT,RECORD,"RELEASED",1L)),denied.calls);
    }

    private static void rejected(boolean state,String raw) throws Exception {
        var fixture=new Fixture();
        fixture.request(state,raw).andExpect(status().isBadRequest());
        assertEquals(List.of(),fixture.calls);
    }

    private static final class Fixture {
        final List<List<Object>> calls=new ArrayList<>();
        final MockMvc mvc;
        boolean allowed=true;

        Fixture() {
            var service=new SchoolStudentRecognitionService(sql -> {
                throw new AssertionError("HTTP input fixture must not access a database");
            },null) {
                @Override StudentHonourReceipt draft(String actor,UUID school,UUID student,UUID year,String kind,String title) {
                    calls.add(List.of(actor,school,student,year,kind,title));
                    if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                    return new StudentHonourReceipt(RECORD,"DRAFT",0);
                }

                @Override StudentHonourReceipt change(String actor,UUID school,UUID student,UUID id,String target,long expected) {
                    calls.add(List.of(actor,school,student,id,target,expected));
                    if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                    return new StudentHonourReceipt(RECORD,target,expected+1);
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolStudentRecognition(service))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(boolean state,String raw) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                var request=state?put(ROOT+"/"+RECORD+"/state"):post(ROOT);
                return mvc.perform(request.characterEncoding(StandardCharsets.UTF_8).contentType(MediaType.APPLICATION_JSON).content(raw));
            } finally { SecurityContextHolder.clearContext(); }
        }
    }
}
