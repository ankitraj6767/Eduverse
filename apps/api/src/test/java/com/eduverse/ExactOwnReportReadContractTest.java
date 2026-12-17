package com.eduverse;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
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

final class ExactOwnReportReadContractTest {
    private static UUID id(int n){return new UUID(0,n);}
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), LEARNER=id(4), CARD=id(5), OTHER=id(6),
        OTHER_CARD=id(7), TEMPLATE=id(8);
    private static final String ACTOR="synthetic-own-report-reader";
    private static final String URL="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/terms/"+TERM+"/my-report-card";
    private static final String CURSOR="X-Eduverse-Report-Cursor", VERSION="X-Eduverse-Report-Version";
    private static final CardReleaseIdentity EXACT=new CardReleaseIdentity(LEARNER,CARD,4,2);
    private static final CardContent CONTENT=new CardContent("Synthetic learner","Original class","A","Original term","Original report",
        List.of(new ReportTemplateSection("TEACHER_REMARKS","Notes")),List.of(),List.of(),"Exact stored note",null);

    @Test void exactCurrentSelectionReturnsSameDocumentWithoutIdentifiersOrCaching() throws Exception {
        var f=new Fixture(EXACT,new CardReleaseIdentity(LEARNER,CARD,5,2));
        f.read(true,CARD.toString(),"2").andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.teacherRemarks").value("Exact stored note"))
            .andExpect(jsonPath("$.cursor").doesNotExist()).andExpect(jsonPath("$.cardId").doesNotExist())
            .andExpect(jsonPath("$.studentId").doesNotExist());
        f.done(2,1);
    }

    @Test void sameReleasedVersionOnAnotherLearnerDoesNotSatisfyTheListedCursor() throws Exception {
        var f=new Fixture(new CardReleaseIdentity(OTHER,OTHER_CARD,4,2));
        f.read(true,CARD.toString(),"2").andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        f.done(1,0);
    }

    @Test void changedReleasedRevisionOrAbsentAccountGetsTheSameNotFoundBeforeSnapshot() throws Exception {
        var changed=new Fixture(new CardReleaseIdentity(LEARNER,CARD,4,3));
        changed.read(true,CARD.toString(),"2").andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        changed.done(1,0);
        var absent=new Fixture((CardReleaseIdentity)null);
        absent.read(true,CARD.toString(),"2").andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        absent.done(1,0);
    }

    @Test void finalExactAuthorityMustStillMatchBeforeResponse() throws Exception {
        var f=new Fixture(EXACT,(CardReleaseIdentity)null);
        f.read(true,CARD.toString(),"2").andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"));
        f.done(2,1);
    }

    @Test void legacyOwnRouteKeepsTheExistingResultWhenOnlyTheDraftMoves() throws Exception {
        var f=new Fixture(EXACT,new CardReleaseIdentity(LEARNER,CARD,5,2));
        f.read(false,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(2)).andExpect(jsonPath("$.teacherRemarks").value("Exact stored note"));
        f.done(2,1);
    }

    @Test void legacyOwnRouteDiscardsAPreparedReportWhenItsExactAuthorityOrReleaseChanges() throws Exception {
        for(var latest:new CardReleaseIdentity[]{null,
                new CardReleaseIdentity(LEARNER,CARD,5,3),
                new CardReleaseIdentity(OTHER,OTHER_CARD,5,2)}) {
            var f=new Fixture(EXACT,latest);
            f.read(false,null).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").doesNotExist()).andExpect(jsonPath("$.teacherRemarks").doesNotExist());
            f.done(2,1);
        }
    }

    @Test void requireOnceOnlyCanonicalHeadersBeforeAnyRead() throws Exception {
        var f=new Fixture();
        f.read(true,null).andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
        f.read(true,null,"2").andExpect(status().isBadRequest());
        f.read(true,CARD.toString()).andExpect(status().isBadRequest());
        f.read(true,CARD.toString(),"2","3").andExpect(status().isBadRequest());
        f.read(true,"00000000-0000-0000-0000-00000000000A","2").andExpect(status().isBadRequest());
        f.read(true,"0-0-0-0-5","2").andExpect(status().isBadRequest());
        for(var bad:List.of("0","02","2.0","1e1","9007199254740992"," 2","-2","2,3"))
            f.read(true,CARD.toString(),bad).andExpect(status().isBadRequest());
        f.done(0,0);
    }

    private static final class Fixture {
        final MockMvc mvc;
        final ArrayDeque<Optional<CardReleaseIdentity>> rows=new ArrayDeque<>();
        int reads,snapshots,scopes;
        boolean exact;
        Fixture(CardReleaseIdentity... found){
            for(var row:found)rows.add(Optional.ofNullable(row));
            JdbcClient db=this::statement;
            var schools=new SchoolService(db);
            var drafts=new ReportCardDraftService(db,schools,null,null,new ObjectMapper()) {
                @Override ReportCardDraft version(UUID school,ReportCardIdentity card,Long revision){
                    assertEquals(SCHOOL,school);
                    assertEquals(new ReportCardIdentity(CARD,4),card);
                    assertEquals(2L,revision);
                    snapshots++;
                    return new ReportCardDraft(CARD,TEMPLATE,4,revision,CONTENT);
                }
            };
            mvc=MockMvcBuilders.standaloneSetup(new ReportCardReleases(new ReportCardReleaseService(db,schools,drafts,null)))
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver()).setControllerAdvice(new ApiErrors()).build();
        }

        ResultActions read(boolean mode,String cursor,String... versions) throws Exception {
            exact=mode;
            var request=get(URL+(exact?"/exact":""));
            if(cursor!=null)request.header(CURSOR,cursor);
            if(versions.length!=0)request.header(VERSION,(Object[])versions);
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(ACTOR).build();
            SecurityContextHolder.getContext().setAuthentication(new JwtAuthenticationToken(jwt));
            try {return mvc.perform(request);}
            finally {SecurityContextHolder.clearContext();}
        }

        void done(int wantedReads,int wantedSnapshots){
            assertEquals(wantedReads,reads); assertEquals(wantedSnapshots,snapshots);
            assertEquals(wantedReads==0?0:1,scopes); assertTrue(rows.isEmpty());
        }

        JdbcClient.StatementSpec statement(String source){
            var sql=source.strip().replaceAll("\\s+"," ");
            boolean scope=sql.equals("select set_config('eduverse.school_id', :school, true)");
            boolean pinned=!scope&&(exact||reads>0);
            if(!scope){
                assertTrue(sql.contains("join school s on s.id=c.school_id and s.active"));
                assertTrue(sql.contains("m.school_id=c.school_id and m.subject=:actor and m.active"));
                assertTrue(sql.contains("where c.school_id=:school and c.year_id=:year and c.term_id=:term"));
                assertTrue(sql.contains("a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null"));
                assertTrue(sql.contains("from student_account a"));
                assertTrue(sql.contains("r.school_id=c.school_id and r.card_id=c.id and r.released_version is not null"));
                assertEquals(pinned,sql.contains("c.id=:expectedCard and r.released_version=:expectedVersion"));
                assertFalse(sql.contains("guardian_relationship"));
            }
            var bindings=new HashMap<String,Object>();
            return proxy(JdbcClient.StatementSpec.class,(self,method,args)->switch(method.getName()){
                case "param" -> {
                    assertNull(bindings.put((String)args[0],args[1])); yield self;
                }
                case "query" -> {
                    assertEquals(scope?String.class:CardReleaseIdentity.class,args[0]);
                    var wanted=new HashMap<String,Object>(scope?Map.of("school",SCHOOL.toString()):
                        Map.of("school",SCHOOL,"year",YEAR,"term",TERM,"actor",ACTOR));
                    if(pinned){wanted.put("expectedCard",CARD); wanted.put("expectedVersion",2L);}
                    assertEquals(wanted,bindings);
                    yield proxy(JdbcClient.MappedQuerySpec.class,(ignored,out,unused)->{
                        assertEquals(scope?"single":"optional",out.getName());
                        if(scope){scopes++; return SCHOOL.toString();}
                        reads++;
                        var result=rows.removeFirst();
                        return pinned?result.filter(r->r.id().equals(bindings.get("expectedCard"))&&
                            r.releasedVersion()==(Long)bindings.get("expectedVersion")):result;
                    });
                }
                default -> throw new AssertionError("No unexpected report read/write");
            });
        }
    }

    private static <T>T proxy(Class<T> type,java.lang.reflect.InvocationHandler impl){
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},impl));
    }
}
