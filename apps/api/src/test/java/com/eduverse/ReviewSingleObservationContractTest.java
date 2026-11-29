package com.eduverse;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.sql.ResultSet;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class ReviewSingleObservationContractTest {
    private static UUID id(int n){return new UUID(0,n);}
    private static final UUID SCHOOL=id(1),YEAR=id(2),TERM=id(3),STUDENT=id(4),CLASS=id(5),CARD=id(6),TEMPLATE=id(7);
    private static final String ACTOR="synthetic-report-reviewer";
    private static final String URL="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/terms/"+TERM+
        "/students/"+STUDENT+"/report-card/review";
    private static final ObjectMapper JSON=new ObjectMapper();

    @Test void currentDraftAndLegitimateEarlierReleasePointersComeFromOneObservation() throws Exception {
        var fixture=new Fixture(new ReportReviewStatus(4,3L,2L),true,false);
        fixture.getReport().andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.current.id").value(CARD.toString()))
            .andExpect(jsonPath("$.current.cardRevision").value(3)).andExpect(jsonPath("$.current.version").value(3))
            .andExpect(jsonPath("$.current.content.teacherRemarks").value("Draft note"))
            .andExpect(jsonPath("$.review.reviewRevision").value(4))
            .andExpect(jsonPath("$.review.approvedVersion").value(3)).andExpect(jsonPath("$.review.releasedVersion").value(2));
        assertEquals(1,fixture.observations);
    }

    @Test void unreviewedDraftStillReturnsZeroAndNullPointers() throws Exception {
        var fixture=new Fixture(new ReportReviewStatus(0,null,null),true,false);
        fixture.getReport().andExpect(status().isOk()).andExpect(jsonPath("$.current.version").value(3))
            .andExpect(jsonPath("$.review.reviewRevision").value(0)).andExpect(jsonPath("$.review.approvedVersion").doesNotExist())
            .andExpect(jsonPath("$.review.releasedVersion").doesNotExist());
        assertEquals(1,fixture.observations);
    }

    @Test void deniedScopeCannotQueryReportAndMissingCurrentVersionGetsNotFound() throws Exception {
        var denied=new Fixture(null,false,true);
        denied.getReport().andExpect(status().isForbidden());
        assertEquals(0,denied.observations);
        var missing=new Fixture(null,false,false);
        missing.getReport().andExpect(status().isNotFound());
        assertEquals(1,missing.observations);
    }

    private static final class Fixture {
        int observations;
        final MockMvc mvc;
        Fixture(ReportReviewStatus status,boolean exists,boolean deny){
            JdbcClient db=sql->{
                assertEquals(1,++observations,"only one post-scope read may supply the review view");
                var q=sql.strip().replaceAll("\\s+"," ");
                assertTrue(q.contains("from school_report_card card join school_report_card_revision current_draft"));
                assertTrue(q.contains("current_draft.school_id=card.school_id and current_draft.card_id=card.id and current_draft.version=card.revision"));
                assertTrue(q.contains("left join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id"));
                assertTrue(q.contains("coalesce(review.review_revision,0::bigint)"));
                assertTrue(q.contains("where card.school_id=:school and card.year_id=:year and card.term_id=:term and card.student_id=:student and card.class_id=:class"));
                var bindings=new HashMap<String,Object>();
                return proxy(JdbcClient.StatementSpec.class,(self,method,args)->switch(method.getName()){
                    case "param" -> {
                        assertNull(bindings.put((String)args[0],args[1]));
                        yield self;
                    }
                    case "query" -> {
                        assertEquals(Map.of("school",SCHOOL,"year",YEAR,"term",TERM,"student",STUDENT,"class",CLASS),bindings);
                        var mapper=(RowMapper<?>)args[0];
                        yield proxy(JdbcClient.MappedQuerySpec.class,(ignored,out,unused)->{
                            assertEquals("optional",out.getName());
                            if(!exists)return Optional.empty();
                            var row=proxy(ResultSet.class,(r,get,column)->{
                                assertTrue(get.getName().startsWith("get"));
                                return switch((String)column[0]) {
                                    case "card_id" -> CARD;
                                    case "template_id" -> TEMPLATE;
                                    case "revision","version" -> 3L;
                                    case "review_revision" -> status.reviewRevision();
                                    case "approved_version" -> status.approvedVersion();
                                    case "released_version" -> status.releasedVersion();
                                    case "content" -> JSON.writeValueAsString(new CardContent("Learner","Original class","A","Term","Report",
                                        List.of(new ReportTemplateSection("TEACHER_REMARKS","Notes")),List.of(),List.of(),"Draft note",null));
                                    default -> throw new AssertionError("Unexpected return column");
                                };
                            });
                            return Optional.of(mapper.mapRow(row,0));
                        });
                    }
                    default -> throw new AssertionError("Unexpected review query or write");
                });
            };
            var drafts=new ReportCardDraftService(db,null,null,null,JSON) {
                @Override ReportCardScope scope(String subject,UUID school,UUID year,UUID term,UUID student,String permission){
                    assertEquals(List.of(ACTOR,SCHOOL,YEAR,TERM,STUDENT),List.of(subject,school,year,term,student));
                    assertNull(permission);
                    if(deny)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                    return new ReportCardScope(CLASS,"Original class","A","Learner","Term",
                        LocalDate.of(2026,9,1),LocalDate.of(2026,11,27));
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new ReportCardReleases(new ReportCardReleaseService(db,null,drafts,null)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions getReport() throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try { return mvc.perform(get(URL)); }
            finally { SecurityContextHolder.clearContext(); }
        }
    }

    private static <T>T proxy(Class<T> type,java.lang.reflect.InvocationHandler impl){
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},impl));
    }
}
