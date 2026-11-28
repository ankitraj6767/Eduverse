package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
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

/** Request amount contract only; no ledger side effect or transaction. */
final class RecordedFeeAmountContractTest {
    private static final UUID SCHOOL=new UUID(0,1), INVOICE=new UUID(0,2), OPERATION=new UUID(0,3), RECEIPT=new UUID(0,4);
    private static final String ACTOR="synthetic-fee-clerk";
    private static final LocalDate DAY=LocalDate.of(2026,11,19);
    private static final String PATH="/api/v1/schools/"+SCHOOL+"/fee-invoices/"+INVOICE+"/recorded-payments";

    @Test void anIntegerMinorAmountReachesTheHandlerUnchanged() throws Exception {
        var fixture=new Fixture();
        fixture.request("125").andExpect(status().isCreated());
        assertEquals(new NewRecordedFeePayment(OPERATION,"CASH",125L,DAY),fixture.received);
    }

    @Test void aFractionalMinorAmountIsNotTruncated() throws Exception { rejected("125.5"); }

    @Test void stringAndExponentTokensAreNotWholeMinorUnits() throws Exception {
        rejected("\"125\"");
        rejected("1.25e2");
    }

    @Test void rangeAndNullChecksStillApply() throws Exception {
        for (String invalid : List.of("0","-1","9007199254740992","null")) rejected(invalid);
    }

    private static void rejected(String amount) throws Exception {
        var fixture=new Fixture();
        fixture.request(amount).andExpect(status().isBadRequest());
        assertNull(fixture.received);
    }

    private static final class Fixture {
        NewRecordedFeePayment received;
        final MockMvc mvc=MockMvcBuilders.standaloneSetup(new FeeRecordedPayments(new FeeRecordedPaymentService(null,null,null) {
            @Override RecordedPaymentResult record(String actor,UUID school,UUID invoice,NewRecordedFeePayment input) {
                assertEquals(List.of(ACTOR,SCHOOL,INVOICE),List.of(actor,school,invoice));
                received=input;
                return new RecordedPaymentResult(new RecordedFeePayment(RECEIPT,"RCPT-SYNTHETIC",input.method(),
                    input.receivedOn(),input.amountMinor(),OffsetDateTime.parse("2026-11-19T00:00:00Z"),false,null),true);
            }
        })).setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

        ResultActions request(String amount) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON).content("""
                    {"operationId":"%s","method":"CASH","receivedOn":"%s","amountMinor":%s}
                    """.formatted(OPERATION,DAY,amount)));
            } finally { SecurityContextHolder.clearContext(); }
        }
    }
}
