package com.eduverse;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.lang.reflect.Proxy;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

final class GuardianChildCurrentMembershipContractTest {
    private static final String SUBJECT="synthetic-guardian";
    private static final UUID SCHOOL=new UUID(0,1), CHILD=new UUID(0,3), AFTER=new UUID(0,2);
    private static final String URL="/api/v1/schools/"+SCHOOL+"/my-children";

    @Test void activeGuardianGetsOnlyExactLinkedProjectionWithExistingCursor() throws Exception {
        var fixture=new Fixture(true,AFTER,List.of(new LinkedChild(CHILD,"Synthetic learner")));
        fixture.read(AFTER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json")).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].studentId").value(CHILD.toString()))
            .andExpect(jsonPath("$[0].displayName").value("Synthetic learner"));
        fixture.done();
    }

    @Test void activeGuardianWithNoLinkedChildrenRemainsAnEmptyPage() throws Exception {
        var fixture=new Fixture(true,null,List.of());
        fixture.read(null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(0));
        fixture.done();
    }

    @Test void inactiveInitialScopeIsForbiddenWithoutChildQuery() throws Exception {
        var fixture=new Fixture(false,null,List.of());
        fixture.read(null).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"));
        fixture.done();
    }

    @Test void staleOriginalPageIsNeverReturnedAfterTheFreshExactPageChanges() throws Exception {
        var fixture=new Fixture(true,AFTER,List.of(new LinkedChild(CHILD,"Synthetic old name")),
            true,List.of(),true);
        fixture.read(AFTER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(0));
        fixture.done();
    }

    @Test void memberLostAfterOriginalOrFreshPageCannotReceiveAnyProjection() throws Exception {
        for(boolean afterOriginal:List.of(true,false)){
            var child=new LinkedChild(CHILD,"Synthetic learner");
            var fixture=new Fixture(true,AFTER,List.of(child),!afterOriginal,List.of(child),false);
            fixture.read(AFTER).andExpect(status().isForbidden()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.studentId").doesNotExist()).andExpect(jsonPath("$.displayName").doesNotExist());
            fixture.done();
        }
    }

    private record Step(List<String> sql,Map<String,Object> bindings,Class<?> projection,String terminal,Object result) {}
    private static final class Fixture {
        private final ArrayDeque<Step> steps=new ArrayDeque<>();
        private final MockMvc mvc;
        Fixture(boolean active,UUID after,List<LinkedChild> children){
            this(active,after,children,active,children,active);
        }

        Fixture(boolean active,UUID after,List<LinkedChild> children,boolean afterFirst,List<LinkedChild> fresh,boolean afterFresh){
            membership(active);
            if(active){
                steps.add(new Step(List.of("select set_config('eduverse.school_id', :school, true)"),
                    Map.of("school",SCHOOL.toString()),String.class,"single",SCHOOL.toString()));
                page(after,children);
                membership(afterFirst);
                if(afterFirst){
                    page(after,fresh);
                    membership(afterFresh);
                }
            }
            JdbcClient db=this::statement;
            mvc=MockMvcBuilders.standaloneSetup(new Guardians(new GuardianService(db,new SchoolService(db)),null))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).build();
        }

        private void membership(boolean active){
            steps.add(new Step(List.of("select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active",
                "where m.school_id=:school and m.subject=:subject and m.active"),Map.of("school",SCHOOL,"subject",SUBJECT),
                Boolean.class,"single",active));
        }

        private void page(UUID after,List<LinkedChild> children){
                var bindings=new HashMap<String,Object>(Map.of("school",SCHOOL,"subject",SUBJECT,"limit",5));
                if(after!=null)bindings.put("after",after);
                steps.add(new Step(List.of("select g.student_id,s.display_name",
                    "join student s on s.school_id=g.school_id and s.id=g.student_id",
                    "join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active",
                    "join school sh on sh.id=g.school_id and sh.active",
                    "where g.school_id=:school and g.subject=:subject and g.revoked_at is null"
                        +(after==null?"":" and g.student_id>:after")+" order by g.student_id limit :limit"),
                    bindings,LinkedChild.class,"list",children));
        }

        ResultActions read(UUID after) throws Exception {
            var request=get(URL).param("limit","5");
            if(after!=null)request.param("after",after.toString());
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(SUBJECT).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try { return mvc.perform(request); }
            finally { SecurityContextHolder.clearContext(); }
        }

        void done(){assertTrue(steps.isEmpty());}

        JdbcClient.StatementSpec statement(String sql){
            var step=steps.pollFirst();
            assertNotNull(step,"unexpected child query or write");
            var normalized=sql.strip().replaceAll("\\s+"," ");
            for(var exact:step.sql())assertTrue(normalized.contains(exact),exact);
            var bindings=new HashMap<String,Object>();
            return proxy(JdbcClient.StatementSpec.class,(self,method,args)->switch(method.getName()){
                case "param" -> {
                    assertEquals(2,args.length);
                    assertNull(bindings.put((String)args[0],args[1]));
                    yield self;
                }
                case "query" -> {
                    assertEquals(step.projection(),args[0]); assertEquals(step.bindings(),bindings);
                    yield proxy(JdbcClient.MappedQuerySpec.class,(query,terminal,unused)->{
                        assertEquals(step.terminal(),terminal.getName()); return step.result();
                    });
                }
                default -> throw new AssertionError("Unexpected child query or write");
            });
        }
    }

    private static <T>T proxy(Class<T> type,java.lang.reflect.InvocationHandler impl){
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},impl));
    }
}
