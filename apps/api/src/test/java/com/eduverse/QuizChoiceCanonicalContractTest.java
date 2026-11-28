package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class QuizChoiceCanonicalContractTest {
    private static final UUID SCHOOL=new UUID(0,1),YEAR=new UUID(0,2),CLS=new UUID(0,3),
        COURSE=new UUID(0,4),QUIZ=new UUID(0,5);
    private static final String ACTOR="synthetic-quiz-author";
    private static final String ROUTE="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+
        "/classes/"+CLS+"/learning-courses/"+COURSE+"/quizzes/"+QUIZ+"/questions";
    private static final List<String> SCOPED=List.of("scope","require","assignment-lock","require","course","require","quiz","require");

    @Test void canonicallyIdenticalAnswerOptionsAreRejectedBeforePositionOrWrites() throws Exception {
        var fixture=new Fixture();
        fixture.request(List.of("Café","cafe\u0301"),0,0).andExpect(status().isBadRequest());
        assertEquals(SCOPED,fixture.calls);
    }

    @Test void distinctAccentsAndMultilingualChoicesKeepTheirActualSpellingOrderAndAnswerIndex() throws Exception {
        var fixture=new Fixture();
        var options=List.of("Cafe\u0301","Cafe","किताब");
        fixture.request(options,2,0).andExpect(status().isCreated());
        assertEquals(List.of("scope","require","assignment-lock","require","course","require","quiz","require",
            "position","insert","audit","revision","questions"),fixture.calls);
        assertEquals(options,fixture.json.readTree(fixture.savedLabels).valueStream().map(n->n.asText()).toList());
        assertEquals(2,fixture.savedIndex);
    }

    @Test void establishedCaseTrimAndRevisionRulesStillApply() throws Exception {
        var duplicate=new Fixture();
        duplicate.request(List.of("  Delhi ","delhi"),0,0).andExpect(status().isBadRequest());
        assertEquals(SCOPED,duplicate.calls);
        var stale=new Fixture();
        stale.request(List.of("Café","cafe\u0301"),0,1).andExpect(status().isConflict());
        assertEquals(SCOPED,stale.calls);
    }

    private static final class Fixture {
        final List<String> calls=new ArrayList<>();
        final ObjectMapper json=new ObjectMapper();
        final MockMvc mvc;
        String savedLabels;
        int savedIndex=-1;

        Fixture() {
            JdbcClient db=this::statement;
            var schools=new SchoolService(db) {
                @Override void require(String subject,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"learning.quizzes.manage"),List.of(subject,school,permission));
                    calls.add("require");
                }
                @Override boolean hasPermission(String subject,UUID school,String permission) {
                    assertEquals(List.of(ACTOR,SCHOOL,"academics.manage"),List.of(subject,school,permission));
                    return true;
                }
            };
            var learning=new SchoolLearningService(db,schools,null) {
                @Override void scope(UUID school) { assertEquals(SCHOOL,school); calls.add("scope"); }
            };
            mvc=MockMvcBuilders.standaloneSetup(new SchoolLearningQuizzes(new LearningQuizService(db,schools,learning,null,json)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        ResultActions request(List<String> choices,int correct,int revision) throws Exception {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            var data=Map.of("prompt","Which one is correct?","choices",choices,"correctIndex",correct,"expectedRevision",revision);
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {
                return mvc.perform(post(ROUTE).characterEncoding(StandardCharsets.UTF_8).contentType(MediaType.APPLICATION_JSON)
                    .content(json.writeValueAsBytes(data)));
            } finally { SecurityContextHolder.clearContext(); }
        }

        JdbcClient.StatementSpec statement(String sql) {
            var bound=new HashMap<String,Object>();
            String statement=sql.stripLeading();
            final String kind;
            if(statement.contains("pg_advisory_xact_lock"))kind="assignment-lock";
            else if(statement.startsWith("select state from learning_course"))kind="course";
            else if(statement.startsWith("select id,title,state,revision from learning_quiz"))kind="quiz";
            else if(statement.startsWith("select coalesce(max(position),0)+1"))kind="position";
            else if(statement.startsWith("insert into learning_quiz_question"))kind="insert";
            else if(statement.startsWith("insert into audit_event"))kind="audit";
            else if(statement.startsWith("update learning_quiz set revision=revision+1"))kind="revision";
            else if(statement.startsWith("select id,position,prompt,choices::text"))kind="questions";
            else throw new AssertionError("Unexpected SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> {
                        calls.add(kind);
                        if(kind.equals("course"))assertEquals(Map.of("school",SCHOOL,"course",COURSE,"year",YEAR,"class",CLS),bound);
                        if(kind.equals("quiz"))assertEquals(Map.of("school",SCHOOL,"course",COURSE,"quiz",QUIZ),bound);
                        yield query(kind);
                    }
                    case "update" -> {
                        calls.add(kind);
                        assertEquals(SCHOOL,bound.get("school"));
                        if(kind.equals("insert")) {
                            assertEquals(COURSE,bound.get("course"));
                            assertEquals(QUIZ,bound.get("quiz"));
                            savedLabels=(String)bound.get("choices");
                            savedIndex=(Integer)bound.get("correct");
                        }
                        yield 1;
                    }
                    default -> throw new AssertionError("Unexpected statement operation: "+method.getName());
                }));
        }

        Object query(String kind) {
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->switch(kind+"/"+method.getName()) {
                    case "course/optional" -> Optional.of("DRAFT");
                    case "quiz/optional" -> Optional.of(new LearningQuiz(QUIZ,"Synthetic Quiz","DRAFT",0));
                    case "position/single","assignment-lock/single" -> 1;
                    case "revision/single" -> new LearningQuiz(QUIZ,"Synthetic Quiz","DRAFT",1);
                    case "questions/list" -> List.of();
                    default -> throw new AssertionError("Unexpected fixture query: "+kind+"/"+method.getName());
                });
        }
    }
}
