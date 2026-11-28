package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** Request representation only: no actual enrollment writes, authority or transaction proofs. */
final class AdmissionEnrollmentRevisionContractTest {
    private static final UUID SCHOOL=new UUID(0,1), CASE=new UUID(0,2), LEARNER=new UUID(0,3);
    private static final String ACTOR="synthetic-admission-registrar", NUMBER="QA-REVISION";
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/admission-cases/"+CASE+"/enrollment";

    @Test void exactJsonIntegerReachesTheExistingEnrollmentHandlerUnchanged() throws Exception {
        var fixture=new Fixture();
        fixture.request("2").andExpect(status().isOk());
        assertEquals(new EnrollAdmission(NUMBER, 2L), fixture.received);
    }

    @Test void decimalIsNotAnExactReviewedRevision() throws Exception { rejected("2.5"); }

    @Test void stringIsNotAnExactReviewedRevision() throws Exception { rejected("\"2\""); }

    @Test void supportedRangeAndNullStillUseTheExistingValidation() throws Exception {
        for (String invalid : List.of("-1", "9007199254740992", "null")) rejected(invalid);
    }

    private static void rejected(String value) throws Exception {
        var fixture=new Fixture();
        fixture.request(value).andExpect(status().isBadRequest());
        assertNull(fixture.received);
    }

    private static final class Fixture {
        EnrollAdmission received;
        final MockMvc mvc=MockMvcBuilders.standaloneSetup(new AdmissionEnrollments(new AdmissionEnrollmentService(null,null) {
            @Override AdmissionEnrollment enroll(String actor, UUID school, UUID id, EnrollAdmission body) {
                assertEquals(List.of(ACTOR,SCHOOL,CASE), List.of(actor,school,id));
                received=body;
                return new AdmissionEnrollment(id,LEARNER,body.studentNumber(),OffsetDateTime.parse("2026-11-19T00:00:00Z"));
            }
        })).setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

        ResultActions request(String value) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(put(PATH).contentType(MediaType.APPLICATION_JSON)
                    .content("{\"studentNumber\":\""+NUMBER+"\",\"expectedRevision\":"+value+"}"));
            } finally { SecurityContextHolder.clearContext(); }
        }
    }
}
