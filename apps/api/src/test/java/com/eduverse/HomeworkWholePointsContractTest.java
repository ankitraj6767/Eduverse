package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;

import java.lang.reflect.Proxy;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.server.ResponseStatusException;

final class HomeworkWholePointsContractTest {
    private static final String ACTOR="synthetic-homework-grader";
    private static final UUID SCHOOL=new UUID(0,1), YEAR=new UUID(0,2), CLS=new UUID(0,3),
        HOMEWORK=new UUID(0,4), STUDENT=new UUID(0,5);
    private static final String SUBMISSIONS="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/classes/"+CLS+
        "/homework/"+HOMEWORK+"/submissions";
    private static final String PATH=SUBMISSIONS+"/"+STUDENT+"/feedback";
    private static final List<String> ACCESS=List.of("academics.submissions.read","academics.submissions.grade","class","submission","proof");

    @Test void rawNonIntegerGradeTokensCannotBeTurnedIntoDifferentScores() {
        assertAll(
            () -> bad("9.7","9.4"),
            () -> bad("8","9.5"),
            () -> bad("8.1","9"),
            () -> bad("8e0","9"),
            () -> bad("\"8\"","9"),
            () -> bad("8","\"9\""));
    }

    @Test void wholeScoresAtBothAcceptedBoundsRetainExactGradingWrites() throws Exception {
        var insert=new Fixture();
        insert.request("0","1",2,0).andExpect(status().isOk());
        assertEquals(List.of("academics.submissions.read","academics.submissions.grade","class","submission","proof","insert","audit","view","proof"),insert.calls);
        assertEquals(Map.of("school",SCHOOL,"id",HOMEWORK,"student",STUDENT,"submission",2L,"score",0,"max",1,"comment","Nice work"),insert.scoreBind);
        var interior=new Fixture();
        interior.request("8","9",2,0).andExpect(status().isOk());
        assertEquals(8,interior.scoreBind.get("score"));
        assertEquals(9,interior.scoreBind.get("max"));
        var update=new Fixture();
        update.request("1000","1000",2,4).andExpect(status().isOk());
        assertEquals(List.of("academics.submissions.read","academics.submissions.grade","class","submission","proof","update","audit","view","proof"),update.calls);
        assertEquals(Map.of("school",SCHOOL,"id",HOMEWORK,"student",STUDENT,"submission",2L,"score",1000,
            "max",1000,"comment","Nice work","expected",4L),update.scoreBind);
    }

    @Test void firstGradeAndRegradeUseTheStatementClockAfterCheckingTheExactSubmission() throws Exception {
        for(int expected : List.of(0,4)) {
            var fixture=new Fixture();
            fixture.request("8","9",2,expected).andExpect(status().isOk());
            assertEquals(List.of("academics.submissions.read","academics.submissions.grade","class","submission","proof",
                expected==0?"insert":"update","audit","view","proof"),fixture.calls);
            assertEquals(2L,fixture.scoreBind.get("submission"));
            assertEquals(expected==0?null:4L,fixture.scoreBind.get("expected"));
            var sql=fixture.scoreSql;
            if(expected==0) {
                assertTrue(sql.contains("comment,graded_at) values(:school,:id,:student,:submission,:score,:max,:comment,statement_timestamp())"));
            }else{
                assertTrue(sql.contains("graded_at=statement_timestamp()"));
            }
        }
    }

    @Test void priorBeanBoundsPermissionSubmissionAndScoreChecksStillHold() throws Exception {
        assertAll(
            () -> bad("null","9"),
            () -> bad("2","null"),
            () -> bad("-1","9"),
            () -> bad("3","1001"),
            () -> bad("3","0"),
            () -> bad("2147483648","9"));
        var excessive=new Fixture();
        excessive.request("10","9",2,0).andExpect(status().isBadRequest());
        assertEquals(ACCESS,excessive.calls);
        var stale=new Fixture();
        stale.request("8","9",1,0).andExpect(status().isConflict());
        assertEquals(ACCESS,stale.calls);
        var denied=new Fixture();
        denied.mayGrade=false;
        denied.request("8","9",2,0).andExpect(status().isForbidden());
        assertEquals(List.of("academics.submissions.read","academics.submissions.grade"),denied.calls);
    }

    @Test void existingOriginalYearSubmissionRemainsInExactScopedStaffRoster() throws Exception {
        var fixture=new Fixture();
        fixture.list().andExpect(status().isOk()).andExpect(jsonPath("$[0].studentId").value(STUDENT.toString()))
            .andExpect(jsonPath("$[0].answer").value("Original class answer"))
            .andExpect(jsonPath("$[0].revision").value(2));
        assertEquals(List.of("academics.submissions.read","class","homework","submission-list"),fixture.calls);
    }

    @Test void successorPlacementAloneDoesNotProvideOriginalClassEvidenceForGradeOrRoster() throws Exception {
        var notOriginal=new Fixture();
        notOriginal.originalPlacement=false;
        notOriginal.request("8","9",2,0).andExpect(status().isNotFound());
        assertEquals(ACCESS,notOriginal.calls);
        assertNull(notOriginal.scoreBind);
        var roster=new Fixture();
        roster.originalPlacement=false;
        roster.list().andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        assertEquals(List.of("academics.submissions.read","class","homework","submission-list"),roster.calls);
    }

    private static void bad(String score,String maximum) throws Exception {
        var fixture=new Fixture();
        var result=fixture.request(score,maximum,2,0).andReturn().getResponse();
        assertEquals(400,result.getStatus(),result.getContentAsString());
        assertEquals(List.of(),fixture.calls);
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final MockMvc mvc;
        Map<String,Object> scoreBind;
        String scoreSql;
        boolean mayGrade=true;
        // Prescribed positive and absent original placement projections; no placement mutation or DB.
        boolean originalPlacement=true;

        Fixture() {
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void require(String actor,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL),List.of(actor,school));
                    calls.add(permission);
                    if(!mayGrade&&permission.equals("academics.submissions.grade"))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
            };
            var homework=new HomeworkService(db,schools,null) {
                @Override boolean access(String actor,UUID school,UUID year,UUID cls,boolean write) {
                    assertEquals(List.of(ACTOR,SCHOOL,YEAR,CLS,false),List.of(actor,school,year,cls,write));
                    calls.add("class");
                    return false;
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new HomeworkFeedbacks(new HomeworkFeedbackService(db,schools,homework)),
                new HomeworkSubmissions(new HomeworkSubmissionService(db,schools,homework)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(String score,String maximum,int submission,int revision) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(put(PATH).contentType(MediaType.APPLICATION_JSON).content("""
                    {"score":%s,"maxScore":%s,"submissionRevision":%d,"expectedRevision":%d,"comment":"  Nice work  "}
                    """.formatted(score,maximum,submission,revision)));
            } finally { SecurityContextHolder.clearContext(); }
        }

        ResultActions list() throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(get(SUBMISSIONS));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            var statement=sql.stripLeading();
            final String kind;
            if(statement.startsWith("select w.revision"))kind="submission";
            else if(statement.startsWith("with effective as"))kind="proof";
            else if(statement.startsWith("select w.student_id,s.display_name"))kind="submission-list";
            else if(statement.startsWith("select exists(select 1 from class_homework"))kind="homework";
            else if(statement.startsWith("insert into homework_feedback"))kind="insert";
            else if(statement.startsWith("update homework_feedback"))kind="update";
            else if(statement.startsWith("insert into audit_event"))kind="audit";
            else if(statement.startsWith("select submission_revision,score,max_score"))kind="view";
            else throw new AssertionError("Unexpected SQL: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "update" -> {
                        calls.add(kind);
                        if(kind.equals("insert")||kind.equals("update")) {
                            scoreBind=Map.copyOf(bound);
                            scoreSql=statement.replaceAll("\\s+"," ");
                        }
                        yield 1;
                    }
                    case "query" -> {
                        calls.add(kind);
                        if(kind.equals("submission")) {
                            assertEquals(Map.of("school",SCHOOL,"id",HOMEWORK,"student",STUDENT,"year",YEAR,"class",CLS),bound);
                            assertTrue(sql.contains("for share of w"));
                        }
                        if(kind.equals("homework"))assertEquals(Map.of("school",SCHOOL,"id",HOMEWORK,"year",YEAR,"class",CLS),bound);
                        if(kind.equals("submission-list"))assertEquals(Map.of("school",SCHOOL,"id",HOMEWORK,"year",YEAR,"class",CLS,"limit",50),bound);
                        if(kind.equals("submission")||kind.equals("submission-list")) {
                            var compact=sql.strip().replaceAll("\\s+"," ");
                            assertTrue(compact.contains("join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id "
                                + "and p.class_id=h.class_id and p.student_id=w.student_id"));
                            assertTrue(compact.contains("h.year_id=:year and h.class_id=:class"));
                        }
                        yield query(kind);
                    }
                    default -> throw new AssertionError("Unexpected grade JDBC operation: "+method.getName());
                }));
        }

        Object query(String kind) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "homework/single" -> true;
                    case "submission/optional" -> originalPlacement?Optional.of(2L):Optional.empty();
                    case "proof/single" -> new HomeworkFeedbackService.CurrentFeedbackBasis(true,true,originalPlacement?2L:null,
                        scoreBind==null?null:(Long)scoreBind.getOrDefault("expected",0L)+1);
                    case "submission-list/list" -> originalPlacement?List.of(new ReviewedHomeworkAnswer(STUDENT,"Exact learner",
                        "Original class answer",2L,OffsetDateTime.parse("2027-01-01T09:30:00Z"))):List.of();
                    case "view/optional" -> Optional.of(new HomeworkFeedback(2L,(Integer)scoreBind.get("score"),(Integer)scoreBind.get("max"),
                        (String)scoreBind.get("comment"),false,(Long)scoreBind.getOrDefault("expected",0L)+1,
                        OffsetDateTime.parse("2027-01-01T09:30:00Z")));
                    default -> throw new AssertionError("Unexpected grade query: "+kind+"/"+method.getName());
                });
        }
    }
}
