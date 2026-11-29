package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class AttendanceRevisionTokenContractTest {
    private static final UUID SCHOOL=new UUID(0,1), YEAR=new UUID(0,2), CLS=new UUID(0,3),
        STUDENT=new UUID(0,4), OPERATION=new UUID(0,5);
    private static final String ACTOR="synthetic-attendance-staff";
    private static final LocalDate DAY=LocalDate.of(2026,11,20);
    private static final long MAX=9007199254740990L;
    private static final String BASE="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/classes/"+CLS+"/attendance/"+DAY;

    private enum Route {
        MARK("/"+STUDENT), BATCH("/batch"), REVIEW("/batch/reviewed"), VERIFY("/batch/reviewed/verify");
        final String suffix;
        Route(String suffix){this.suffix=suffix;}
        String body(String revision){
            String fields="\"status\":\"PRESENT\",\"expectedRevision\":"+revision;
            if(this==MARK)return "{"+fields+"}";
            return "{"+(this==BATCH?"":"\"operationId\":\""+OPERATION+"\",")
                +"\"marks\":[{\"studentId\":\""+STUDENT+"\","+fields+"}]}";
        }
    }

    @Test void noNonIntegerOrOutOfBoundsRevisionReachesAnyAttendanceCommand() throws Exception {
        var fixture=new Fixture();
        for(var route:Route.values())
            for(var token:List.of("0.5","12.0","1e1","\"12\"","true","null","-1",
                Long.toString(MAX+1),"9223372036854775808"))
                fixture.call(route,token).andExpect(status().isBadRequest());
        assertEquals(List.of(),fixture.commands);
    }

    @Test void allEndpointsKeepExactIntegerScopeReviewedOperationAndBounds() throws Exception {
        var fixture=new Fixture();
        var expected=new ArrayList<List<Object>>();
        for(var route:Route.values())
            for(long revision:new long[]{0,MAX}){
                fixture.call(route,Long.toString(revision)).andExpect(status().isOk());
                expected.add(List.of(route,revision));
            }
        assertEquals(expected,fixture.commands);
    }

    private static final class Fixture {
        final List<List<Object>> commands=new ArrayList<>();
        final MockMvc mvc=MockMvcBuilders.standaloneSetup(new Attendance(new AttendanceService(null,null,null){
            AttendanceMark accept(Route route,String actor,UUID school,UUID year,UUID cls,LocalDate date,UUID student,
                String answer,long revision) {
                assertEquals(List.of(ACTOR,SCHOOL,YEAR,CLS,DAY,STUDENT,"PRESENT"),List.of(actor,school,year,cls,date,student,answer));
                commands.add(List.of(route,revision));
                return new AttendanceMark(student,AttendanceStatus.PRESENT,revision+1);
            }
            void review(Route route,String actor,UUID school,UUID year,UUID cls,LocalDate date,ReviewedAttendanceInput input) {
                assertEquals(OPERATION,input.operationId());
                assertEquals(1,input.marks().size());
                var mark=input.marks().getFirst();
                accept(route,actor,school,year,cls,date,mark.studentId(),mark.status(),mark.expectedRevision());
            }
            @Override AttendanceMark mark(String actor,UUID school,UUID year,UUID cls,LocalDate date,UUID student,AttendanceInput input) {
                return accept(Route.MARK,actor,school,year,cls,date,student,input.status(),input.expectedRevision());
            }
            @Override AttendanceBatchResult batch(String actor,UUID school,UUID year,UUID cls,LocalDate date,AttendanceBatchInput input) {
                assertEquals(1,input.marks().size());
                var mark=input.marks().getFirst();
                return new AttendanceBatchResult(List.of(
                    accept(Route.BATCH,actor,school,year,cls,date,mark.studentId(),mark.status(),mark.expectedRevision())));
            }
            @Override ReviewedAttendanceSave reviewedBatch(String actor,UUID school,UUID year,UUID cls,LocalDate date,ReviewedAttendanceInput input) {
                review(Route.REVIEW,actor,school,year,cls,date,input);
                return new ReviewedAttendanceSave(new ReviewedAttendanceReceipt(OPERATION,1),true);
            }
            @Override ReviewedAttendanceVerification verifyReviewedBatch(String actor,UUID school,UUID year,UUID cls,
                LocalDate date,ReviewedAttendanceInput input) {
                review(Route.VERIFY,actor,school,year,cls,date,input);
                return new ReviewedAttendanceVerification(new ReviewedAttendanceReceipt(OPERATION,1));
            }
        })).setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();

        ResultActions call(Route route,String token) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(request(route==Route.VERIFY?HttpMethod.POST:HttpMethod.PUT,BASE+route.suffix)
                    .contentType(MediaType.APPLICATION_JSON).content(route.body(token)));
            } finally { SecurityContextHolder.clearContext(); }
        }
    }
}
