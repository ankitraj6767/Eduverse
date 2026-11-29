package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.OffsetDateTime;
import java.util.ArrayList;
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

final class FeeInvoiceRevisionTokenContractTest {
    private static final UUID SCHOOL=new UUID(0,1),INVOICE=new UUID(0,2),PLAN=new UUID(0,3),STUDENT=new UUID(0,4);
    private static final String ACTOR="synthetic-fee-issuer", PREFIX="/api/v1/schools/"+SCHOOL;
    private static final FeeDraft RESULT=new FeeDraft(new FeeDraftSummary(INVOICE,PLAN,STUDENT,"FEE-SYNTH",
        "INR","DRAFT",OffsetDateTime.parse("2026-11-29T00:00:00Z"),0,null),List.of(),0);
    private enum Command {
        ISSUE("/fee-invoices/"+INVOICE+"/issue","expectedRevision",9007199254740990L),
        DRAFT("/fee-plans/"+PLAN+"/draft-invoices/"+STUDENT,"expectedPlanRevision",9007199254740991L);
        final String path,field;
        final long maximum;
        Command(String path,String field,long maximum){this.path=path;this.field=field;this.maximum=maximum;}
    }

    @Test void nonIntegerRevisionTokensNeverEnterEitherCommand() throws Exception {
        var fixture=new Fixture();
        for(var command:Command.values())
            for(var token:List.of("0.5","12.0","1e1","\"12\"","true","null"))
                fixture.request(command,token).andExpect(status().isBadRequest());
        assertEquals(List.of(),fixture.calls);
    }

    @Test void numericBoundsAndPresentIntegerKeepExactReviewedRevisionAndScope() throws Exception {
        var fixture=new Fixture();
        for(var command:Command.values()) {
            fixture.request(command,"0").andExpect(status().isOk());
            fixture.request(command,Long.toString(command.maximum)).andExpect(status().isOk());
            for(var token:List.of("-1",Long.toString(command.maximum+1),"9223372036854775808"))
                fixture.request(command,token).andExpect(status().isBadRequest());
        }
        assertEquals(List.of(List.of(Command.ISSUE,ACTOR,SCHOOL,INVOICE,0L),
            List.of(Command.ISSUE,ACTOR,SCHOOL,INVOICE,Command.ISSUE.maximum),
            List.of(Command.DRAFT,ACTOR,SCHOOL,PLAN,STUDENT,0L),
            List.of(Command.DRAFT,ACTOR,SCHOOL,PLAN,STUDENT,Command.DRAFT.maximum)),fixture.calls);
    }

    private static final class Fixture {
        final List<List<?>> calls=new ArrayList<>();
        final MockMvc mvc=MockMvcBuilders.standaloneSetup(new FeeInvoices(new FeeInvoiceService(null,null) {
            @Override FeeDraft issue(String actor,UUID school,UUID id,long revision) {
                calls.add(List.of(Command.ISSUE,actor,school,id,revision)); return RESULT;
            }
            @Override FeeDraft draft(String actor,UUID school,UUID plan,UUID student,long revision) {
                calls.add(List.of(Command.DRAFT,actor,school,plan,student,revision)); return RESULT;
            }
        })).setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

        ResultActions request(Command command,String token) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(put(PREFIX+command.path).contentType(MediaType.APPLICATION_JSON)
                    .content("{\""+command.field+"\":"+token+"}"));
            } finally { SecurityContextHolder.clearContext(); }
        }
    }
}
