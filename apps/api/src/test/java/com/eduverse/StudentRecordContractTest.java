package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class StudentRecordContractTest {
    private static final UUID SCHOOL=new UUID(0,1), STUDENT=new UUID(0,2);
    private static final String ACTOR="synthetic-student-record-staff", NAME="Synthetic learner";
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/students/"+STUDENT;
    private final List<Long> submitted=new ArrayList<>();
    private final MockMvc mvc=MockMvcBuilders.standaloneSetup(new StudentRecords(new StudentRecordService(null,null){
        @Override StudentRecord record(String actor,UUID school,UUID student){
            assertScope(actor,school,student);
            return new StudentRecord(student,"SYNTHETIC",NAME,0);
        }
        @Override StudentRecord revise(String actor,UUID school,UUID student,StudentRevision body){
            assertScope(actor,school,student);
            assertEquals(NAME,body.displayName());
            submitted.add(body.expectedRevision());
            return new StudentRecord(student,"SYNTHETIC",NAME,body.expectedRevision()+1);
        }
    })).setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

    @BeforeEach void authenticate(){
        var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
        SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
    }

    @AfterEach void clearAuthentication(){SecurityContextHolder.clearContext();}

    @Test void rejectsCoercibleOrOutOfRangeRevisionsBeforeCallingTheCommand()throws Exception {
        for(String token:List.of("0.5","12.0","1e1","\"12\"","true","null","-1","9007199254740991","9223372036854775808"))
            mvc.perform(put(PATH).contentType(MediaType.APPLICATION_JSON).content(body(token)))
                .andExpect(status().isBadRequest());
        assertEquals(List.of(),submitted);
    }

    @Test void acceptsExactBoundsAndPreventsCachingOfPrivateResponses()throws Exception {
        mvc.perform(get(PATH)).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
        for(long expected:new long[]{0,9007199254740990L})
            mvc.perform(put(PATH).contentType(MediaType.APPLICATION_JSON).content(body(Long.toString(expected))))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
        assertEquals(List.of(0L,9007199254740990L),submitted);
    }

    private static void assertScope(String actor,UUID school,UUID student){
        assertEquals(List.of(ACTOR,SCHOOL,STUDENT),List.of(actor,school,student));
    }

    private static String body(String token){
        return "{\"displayName\":\""+NAME+"\",\"expectedRevision\":"+token+"}";
    }
}
