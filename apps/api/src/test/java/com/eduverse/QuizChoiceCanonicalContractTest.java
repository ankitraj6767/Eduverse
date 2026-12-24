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
    private static final List<String> SCOPED=List.of("scope","require","scope","module-lock","module-enabled",
        "require","assignment-lock","require","course","require","quiz","require");

    @Test void canonicallyIdenticalAnswerOptionsAreRejectedBeforePositionOrWrites() throws Exception {
        var fixture=new Fixture();
        fixture.request(List.of("Café","cafe\u0301"),0,0).andExpect(status().isBadRequest());
        assertEquals(SCOPED,fixture.calls);
    }

    @Test void distinctAccentsAndMultilingualChoicesKeepTheirActualSpellingOrderAndAnswerIndex() throws Exception {
        var fixture=new Fixture();
        var options=List.of("Cafe\u0301","Cafe","किताब");
        fixture.request(options,2,0).andExpect(status().isCreated());
        var expected=new ArrayList<>(SCOPED);
        expected.addAll(List.of("position","require","insert","require","audit","require","revision","require",
            "questions","require"));
        assertEquals(expected,fixture.calls);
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
        UUID savedQuestion;
        int savedIndex=-1;

        Fixture() {
            JdbcClient db=this::statement;
            var schools=new SchoolService(db);
            var learning=new SchoolLearningService(db,schools,null);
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
            String statement=sql.strip();
            final String kind;
            if(statement.equals("select set_config('eduverse.school_id', :school, true)"))kind="scope";
            else if(statement.equals("""
                with effective as (
                    select rp.permission from school_membership m
                    join school s on s.id=m.school_id and s.active
                    join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where m.school_id=:school and m.subject=:actor and m.active
                      and not exists (
                        select 1 from school_module_catalog module
                        left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                        where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
                )
                select exists(select 1 from effective where permission='learning.quizzes.manage')
                  and exists (
                    select 1 from school_module_catalog c
                    left join school_module_setting setting on setting.school_id=:school and setting.module_key=c.module_key
                    where c.module_key='learning' and coalesce(setting.enabled,c.default_enabled))
                  and (exists(select 1 from effective where permission='academics.manage')
                    or exists(select 1 from class_staff a
                        join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                        join school s on s.id=a.school_id and s.active
                        where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor))
                """.strip()))kind="require";
            else if(statement.equals("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as module_lock"))kind="module-lock";
            else if(statement.equals("""
                select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
                left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
                where c.module_key='learning'
                """.strip()))kind="module-enabled";
            else if(statement.equals("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as classroom_lock"))kind="assignment-lock";
            else if(statement.equals("""
                select state from learning_course where school_id=:school and id=:course
                    and year_id=:year and class_id=:class for share
                """.strip()))kind="course";
            else if(statement.equals("select id,title,state,revision from learning_quiz where school_id=:school and course_id=:course and id=:quiz for update"))kind="quiz";
            else if(statement.equals("select coalesce(max(position),0)+1 from learning_quiz_question where school_id=:school and course_id=:course and quiz_id=:quiz"))kind="position";
            else if(statement.equals("""
                insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index)
                values(:school,:course,:quiz,:id,:position,:prompt,cast(:choices as jsonb),:correct)
                """.strip()))kind="insert";
            else if(statement.equals("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
                values(:audit,:school,:actor,:action,:id,:target,clock_timestamp())
                """.strip()))kind="audit";
            else if(statement.equals("update learning_quiz set revision=revision+1 where school_id=:school and course_id=:course and id=:quiz returning id,title,state,revision"))kind="revision";
            else if(statement.equals("select id,position,prompt,choices::text as choices,correct_index from learning_quiz_question where school_id=:school and course_id=:course and quiz_id=:quiz order by position"))kind="questions";
            else throw new AssertionError("Unexpected SQL fixture path: "+sql);
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class}, (proxy,method,args)->switch(method.getName()) {
                    case "param" -> { bound.put((String)args[0],args[1]); yield proxy; }
                    case "query" -> {
                        calls.add(kind);
                        switch(kind) {
                            case "scope" -> assertEquals(Map.of("school",SCHOOL.toString()),bound);
                            case "require" -> assertEquals(Map.of("school",SCHOOL,"actor",ACTOR,"year",YEAR,"class",CLS),bound);
                            case "module-lock" -> assertEquals(Map.of("key","eduverse:school-module:"+SCHOOL+":learning"),bound);
                            case "module-enabled" -> assertEquals(Map.of("school",SCHOOL),bound);
                            case "assignment-lock" -> assertEquals(Map.of("key","eduverse:class-staff:"+SCHOOL+":"+YEAR+":"+CLS+":"+ACTOR),bound);
                            case "course" -> assertEquals(Map.of("school",SCHOOL,"course",COURSE,"year",YEAR,"class",CLS),bound);
                            case "quiz","position","revision","questions" -> assertEquals(Map.of("school",SCHOOL,"course",COURSE,"quiz",QUIZ),bound);
                            default -> throw new AssertionError("Unexpected query path: "+kind);
                        }
                        yield query(kind);
                    }
                    case "update" -> {
                        calls.add(kind);
                        switch(kind) {
                            case "insert" -> {
                                savedLabels=(String)bound.get("choices");
                                savedIndex=(Integer)bound.get("correct");
                                savedQuestion=(UUID)bound.get("id");
                                org.junit.jupiter.api.Assertions.assertNotNull(savedQuestion);
                                assertEquals(Map.of("school",SCHOOL,"course",COURSE,"quiz",QUIZ,"id",savedQuestion,
                                    "position",1,"prompt","Which one is correct?","choices",savedLabels,"correct",savedIndex),bound);
                            }
                            case "audit" -> {
                                UUID audit=(UUID)bound.get("audit");
                                org.junit.jupiter.api.Assertions.assertNotNull(audit);
                                assertEquals(Map.of("audit",audit,"school",SCHOOL,"actor",ACTOR,
                                    "action","learning.quiz.question.created","id",savedQuestion,"target",QUIZ),bound);
                            }
                            default -> throw new AssertionError("Unexpected update path: "+kind);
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
                    case "scope/single" -> SCHOOL.toString();
                    case "require/single","module-enabled/single" -> true;
                    case "position/single","assignment-lock/single","module-lock/single" -> 1;
                    case "revision/single" -> new LearningQuiz(QUIZ,"Synthetic Quiz","DRAFT",1);
                    case "questions/list" -> List.of();
                    default -> throw new AssertionError("Unexpected fixture query: "+kind+"/"+method.getName());
                });
        }
    }
}
