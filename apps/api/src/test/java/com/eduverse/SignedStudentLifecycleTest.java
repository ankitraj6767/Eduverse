package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.LinkOption;
import java.nio.file.attribute.PosixFilePermission;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Map;
import java.util.ArrayList;
import java.time.LocalDate;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Current same-learner admission through private report release, with separate synthetic actor scopes.
 * Native signed mode uses genuine disposable Keycloak JWT through Spring's bearer filter;
 * ordinary PG mode injects claims only. No deployed users, fee payment, provider or withdrawal.
 */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SignedStudentLifecycleTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SignedStudentLifecycleTest {
    private static final String REG="river", TEACH="sky", PUB="grove", GUARD="curriculum-reviewer", LEARN="learner", PEER="peer";
    private static final List<String> ACTORS=List.of(REG,TEACH,PUB,GUARD,LEARN,PEER);
    private static final UUID A=id(1), B=id(2), YEAR=id(3), TERM=id(4), CLASS=id(5), SIBLING_CLASS=id(6), SUBJECT=id(7),
        PIPELINE=id(8), FORM=id(9), SIBLING=id(10);
    private static final String ROOT="/api/v1/schools/"+A, FOREIGN="/api/v1/schools/"+B,
        PUBLIC="/api/v1/public/schools/synthetic-current-lifecycle/admission-forms/source-form",
        NAME="Synthetic current lifecycle learner", NUMBER="SYN-LIFECYCLE-CURRENT";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Value("${eduverse.qa.profile.signed:false}") boolean signed;
    @Value("${eduverse.qa.profile.token.file:}") String tokenFile;
    private JsonNode tokens;
    private LocalDate today;
    private record Event(String actor,String action,UUID resource,UUID target,String targetSubject){}
    private final List<Event> expectedEvents=new ArrayList<>();

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean @ConditionalOnProperty(name="eduverse.qa.profile.signed",havingValue="false",matchIfMissing=true)
        JwtDecoder decoder(){return token->{throw new JwtException("Injected synthetic claims only");};}
    }

    @Test void exactAdmittedLearnerReachesReleasedReportWithoutPeerOrHistoricalMutation() throws Exception {
        loadTokens();
        mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/v1/me/schools"))
            .andExpect(status().isUnauthorized());
        if(signed)mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/v1/me/schools")
            .header("Authorization","Bearer synthetic-invalid")).andExpect(status().isUnauthorized());
        seed();
        var peerBefore=snapshot(B);
        var configBefore=config(A);
        var siblingsBefore=sibling(A);
        var initialExternal=external(A);
        JsonNode submitted=post(GUARD,PUBLIC+"/applications",Map.of("applicantName",NAME,"answers",Map.of("program","Day")),200);
        assertThat(submitted.path("reference").asText()).matches("APP-[A-F0-9]{32}");
        assertThat(submitted.path("outcome").asText()).isEqualTo("OPEN");
        assertThat(submitted.size()).isEqualTo(3);
        assertThat(post(GUARD,PUBLIC+"/applications",Map.of("applicantName",NAME,"answers",Map.of("program","Day")),200)).isEqualTo(submitted);
        get(PEER,PUBLIC+"/my-application",404,false);
        get(GUARD,ROOT+"/admission-cases?limit=5",403,false);
        get(REG,FOREIGN+"/admission-cases?limit=5",403,false);
        JsonNode cases=get(REG,ROOT+"/admission-cases?limit=5",200,false);
        assertThat(cases.size()).isEqualTo(1);
        assertThat(cases.get(0).path("reference").asText()).isEqualTo(submitted.path("reference").asText());
        UUID caseId=uuid(cases.get(0),"id");
        String route=ROOT+"/admission-cases/"+caseId, enroll=route+"/enrollment";
        event(GUARD,"admissions.application.submitted",caseId,null,null);
        post(REG,route+"/moves",Map.of("targetStage","review","expectedRevision",0),200);
        event(REG,"admissions.case.moved",caseId,null,null);
        post(REG,route+"/moves",Map.of("targetStage","admitted","expectedRevision",1),403);
        post(TEACH,route+"/moves",Map.of("targetStage","admitted","expectedRevision",0),409);
        JsonNode decision=post(TEACH,route+"/moves",Map.of("targetStage","admitted","expectedRevision",1),200);
        assertThat(decision.path("outcome").asText()).isEqualTo("ADMITTED");
        assertThat(decision.path("revision").asInt()).isEqualTo(2);
        event(TEACH,"admissions.case.decided",caseId,null,null);
        get(GUARD,PUBLIC+"/my-application/verified-status",200,true);
        Map<String,Object> enrollment=Map.of("studentNumber",NUMBER,"expectedRevision",2);
        put(TEACH,enroll,enrollment,403,false);
        put(REG,enroll,Map.of("studentNumber",NUMBER,"expectedRevision",1),409,false);
        JsonNode enrolled=put(REG,enroll,enrollment,200,false);
        UUID learner=uuid(enrolled,"studentId");
        assertThat(learner).isNotEqualTo(SIBLING);
        assertThat(uuid(enrolled,"caseId")).isEqualTo(caseId);
        assertThat(put(REG,enroll,enrollment,200,false)).isEqualTo(enrolled);
        event(REG,"student.created",learner,null,null);
        event(REG,"admissions.case.enrolled",caseId,learner,null);
        assertThat(get(REG,enroll,200,false)).isEqualTo(enrolled);
        String student=ROOT+"/students/"+learner;
        UUID guardInvite=claim(student+"/guardian-invites",GUARD,PEER);
        event(REG,"school.guardian-invite.issued",guardInvite,null,null);
        event(GUARD,"school.guardian.linked",learner,null,subject(GUARD));
        event(GUARD,"school.invite.redeemed",guardInvite,null,subject(GUARD));
        JsonNode children=get(GUARD,ROOT+"/my-children",200,false);
        assertThat(children.size()).isEqualTo(1);
        assertThat(uuid(children.get(0),"studentId")).isEqualTo(learner);
        UUID learnerInvite=claim(student+"/account-invites",LEARN,GUARD);
        event(REG,"school.student-account.invite-issued",learnerInvite,null,null);
        event(LEARN,"school.student-account.linked",learner,null,subject(LEARN));
        event(LEARN,"school.invite.redeemed",learnerInvite,null,subject(LEARN));
        assertThat(get(LEARN,ROOT+"/my-student",200,false).path("displayName").asText()).isEqualTo(NAME);

        String classRoot=ROOT+"/academic-years/"+YEAR+"/classes/"+CLASS;
        String siblingRoot=ROOT+"/academic-years/"+YEAR+"/classes/"+SIBLING_CLASS;
        String mark=classRoot+"/attendance/"+today.minusDays(1)+"/"+learner;
        var present=Map.of("status","PRESENT","expectedRevision",0);
        put(TEACH,mark,present,404,false);
        String place=ROOT+"/academic-years/"+YEAR+"/students/"+learner+"/placement";
        put(GUARD,place,Map.of("classId",CLASS),403,false);
        JsonNode placement=put(REG,place,Map.of("classId",CLASS),200,false);
        assertThat(uuid(placement,"studentId")).isEqualTo(learner);
        assertThat(uuid(placement,"classId")).isEqualTo(CLASS);
        event(REG,"academic.student.placed",learner,CLASS,null);
        JsonNode placements=get(REG,student+"/placements",200,false);
        assertThat(placements.size()).isEqualTo(1);
        put(TEACH,siblingRoot+"/attendance/"+today.minusDays(1)+"/"+learner,present,403,false);
        put(TEACH,mark.replace(ROOT,FOREIGN),present,403,false);
        JsonNode marked=put(TEACH,mark,present,200,false);
        assertThat(marked.path("revision").asInt()).isEqualTo(1);
        assertThat(marked.path("status").asText()).isEqualTo("PRESENT");
        event(TEACH,"academic.attendance.marked",learner,CLASS,null);
        put(TEACH,mark,Map.of("status","ABSENT","expectedRevision",0),409,false);
        String history=ROOT+"/my-attendance/children/"+learner+"?from="+today.minusDays(1)+"&to="+today.minusDays(1);
        JsonNode attendance=get(GUARD,history,200,true);
        assertThat(attendance.size()).isEqualTo(1);
        assertThat(attendance.get(0).path("status").asText()).isEqualTo("PRESENT");
        get(PEER,history,404,false);
        get(GUARD,history.replace(ROOT,FOREIGN),404,false);

        String work=ROOT+"/my-student-homework";
        assertThat(get(LEARN,work,200,false).size()).isZero();
        Map<String,Object> homework=Map.of("termId",TERM,"subjectId",SUBJECT,"title","Synthetic lifecycle homework",
            "instructions","Synthetic exercise.","dueOn",today.plusDays(5));
        post(TEACH,siblingRoot+"/homework",homework,403);
        post(TEACH,classRoot.replace(ROOT,FOREIGN)+"/homework",homework,403);
        UUID task=uuid(post(TEACH,classRoot+"/homework",homework,201),"id");
        event(TEACH,"academic.homework.created",task,CLASS,null);
        assertThat(get(LEARN,work,200,false).size()).isZero();
        String taskPath=classRoot+"/homework/"+task, answer=work+"/"+task+"/submission";
        var response=Map.of("answer","Synthetic lifecycle answer.","expectedRevision",0);
        put(LEARN,answer,response,404,false);
        put(TEACH,taskPath+"/publication",Map.of("published",true,"expectedRevision",1),409,false);
        JsonNode published=put(TEACH,taskPath+"/publication",Map.of("published",true,"expectedRevision",0),200,true);
        assertThat(published.path("published").asBoolean()).isTrue();
        assertThat(published.path("revision").asInt()).isEqualTo(1);
        event(TEACH,"academic.homework.published",task,CLASS,null);
        JsonNode exact=get(TEACH,taskPath,200,true);
        assertThat(uuid(exact,"id")).isEqualTo(task);
        assertThat(exact.path("published").asBoolean()).isTrue();
        get(TEACH,taskPath.replace(ROOT,FOREIGN),403,false);
        assertThat(get(PEER,work,200,false).size()).isZero();
        put(PEER,answer,response,404,false);
        JsonNode answerReceipt=put(LEARN,answer,response,200,false);
        assertThat(answerReceipt.path("revision").asInt()).isEqualTo(1);
        event(LEARN,"academic.homework.submitted",task,learner,null);
        put(LEARN,answer,Map.of("answer","Synthetic stale overwrite.","expectedRevision",0),409,false);
        assertThat(get(LEARN,answer,200,false)).isEqualTo(answerReceipt);
        JsonNode workBefore=get(LEARN,work,200,false);
        assertThat(workBefore.size()).isEqualTo(1);
        assertThat(uuid(workBefore.get(0),"id")).isEqualTo(task);
        assertThat(workBefore.get(0).path("submissionRevision").asInt()).isEqualTo(1);

        String exams=ROOT+"/exam-sessions";
        Map<String,Object> examInput=Map.of("yearId",YEAR,"termId",TERM,"classId",CLASS,"subjectId",SUBJECT,
            "title","Synthetic lifecycle exam","examOn",today.minusDays(1),"startsAt","09:00","endsAt","10:00");
        post(TEACH,exams,examInput,403);
        UUID exam=uuid(post(REG,exams,examInput,201),"id");
        event(REG,"exams.session.created",exam,null,null);
        String examPath=exams+"/"+exam;
        put(REG,examPath+"/state",Map.of("state","PUBLISHED","expectedRevision",0),200,true);
        event(REG,"exams.session.published",exam,null,null);
        post(PUB,examPath+"/mark-policy",Map.of("maximumPoints",100),403);
        post(REG,examPath+"/mark-policy",Map.of("maximumPoints",100),201);
        event(REG,"exams.marks.policy-created",exam,null,null);
        String score=examPath+"/students/"+learner+"/mark", ownResult=ROOT+"/my-exams/"+exam+"/result",
            childResult=ROOT+"/my-exams/"+exam+"/children/"+learner+"/result";
        var scored=Map.of("status","SCORED","points",77.5,"expectedRevision",0);
        put(GUARD,score,scored,403,false);
        put(TEACH,score.replace(learner.toString(),SIBLING.toString()),scored,404,false);
        JsonNode entered=put(TEACH,score,scored,200,false);
        assertThat(entered.path("revision").asInt()).isEqualTo(1);
        assertThat(entered.path("version").asInt()).isEqualTo(1);
        event(TEACH,"exams.marks.recorded",exam,learner,null);
        get(LEARN,ownResult,404,false);
        get(GUARD,childResult,404,false);
        var approve=Map.of("action","APPROVE","expectedRevision",1,"version",1);
        var release=Map.of("action","RELEASE","expectedRevision",2,"version",1);
        put(TEACH,score+"/state",approve,403,false);
        put(REG,score+"/state",approve,200,false);
        event(REG,"exams.marks.approve",exam,learner,null);
        get(GUARD,childResult,404,false);
        put(REG,score+"/state",release,403,false);
        put(PUB,score+"/state",release,200,false);
        event(PUB,"exams.marks.release",exam,learner,null);
        JsonNode result=get(LEARN,ownResult,200,true);
        assertThat(result.path("points").asDouble()).isEqualTo(77.5);
        assertThat(result.path("version").asInt()).isEqualTo(1);
        assertThat(get(GUARD,childResult,200,true)).isEqualTo(result);
        get(PEER,ownResult,404,false);

        String termRoot=ROOT+"/academic-years/"+YEAR+"/terms/"+TERM;
        String card=termRoot+"/students/"+learner+"/report-card", family=termRoot+"/my-report-card/children/"+learner,
            own=termRoot+"/my-report-card", list=ROOT+"/my-report-cards/children/"+learner;
        var sections=List.of(Map.of("kind","EXAM_RESULTS","heading","Exam results"),Map.of("kind","ATTENDANCE_SUMMARY","heading","Attendance"));
        UUID template=uuid(post(REG,ROOT+"/report-card-templates",Map.of("key","synthetic-current-lifecycle","label","Synthetic current report","expectedVersion",0,"sections",sections),201),"id");
        event(REG,"reports.cards.template.version-created",template,null,null);
        var draft=Map.of("templateId",template,"expectedRevision",0);
        put(REG,card,draft,403,false);
        JsonNode cardDraft=put(TEACH,card,draft,200,true);
        UUID cardId=uuid(cardDraft,"id");
        event(TEACH,"reports.cards.draft-version-created",cardId,learner,null);
        assertThat(cardDraft.path("version").asInt()).isEqualTo(1);
        assertThat(cardDraft.path("content").path("exams").size()).isEqualTo(1);
        assertThat(uuid(cardDraft.path("content").path("exams").get(0),"examId")).isEqualTo(exam);
        assertThat(cardDraft.path("content").path("attendance")).isEqualTo(json.valueToTree(List.of(Map.of("status","PRESENT","recordedDays",1))));
        get(GUARD,family,404,false);
        get(LEARN,own,404,false);
        var cardApprove=Map.of("action","APPROVE","expectedReviewRevision",0,"version",1);
        var cardRelease=Map.of("action","RELEASE","expectedReviewRevision",1,"version",1);
        put(TEACH,card+"/review",cardApprove,403,false);
        put(PUB,card+"/review",cardRelease,409,false);
        put(REG,card+"/review",cardApprove,200,true);
        event(REG,"reports.cards.approve",cardId,learner,null);
        get(GUARD,family,404,false);
        assertThat(get(GUARD,list,200,true).size()).isZero();
        put(REG,card+"/review",cardRelease,403,false);
        put(PUB,card+"/review",cardRelease,200,true);
        event(PUB,"reports.cards.release",cardId,learner,null);
        JsonNode released=get(GUARD,family,200,true);
        assertThat(released.path("studentName").asText()).isEqualTo(NAME);
        assertThat(released.path("version").asInt()).isEqualTo(1);
        assertThat(released.path("exams").get(0).path("points").asDouble()).isEqualTo(77.5);
        assertThat(released.path("attendance")).isEqualTo(cardDraft.path("content").path("attendance"));
        assertThat(released.has("studentId")||released.has("id")).isFalse();
        assertThat(get(LEARN,own,200,true)).isEqualTo(released);
        JsonNode listed=get(GUARD,list,200,true);
        assertThat(listed.size()).isEqualTo(1);
        assertThat(uuid(listed.get(0),"cursor")).isEqualTo(cardId);
        String exactFamily=family+"/exact";
        assertThat(getExact(GUARD,exactFamily,cardId,200)).isEqualTo(released);
        get(PEER,own,404,false);
        get(PEER,family,404,false);
        get(GUARD,family.replace(learner.toString(),SIBLING.toString()),404,false);
        get(GUARD,family.replace(ROOT,FOREIGN),404,false);
        getExact(null,exactFamily,cardId,401);
        var stable=snapshot(A);
        put(TEACH,mark,Map.of("status","ABSENT","expectedRevision",0),409,false);
        put(LEARN,answer,Map.of("answer","Synthetic stale overwrite.","expectedRevision",0),409,false);
        put(PUB,card+"/review",cardRelease,409,false);
        assertThat(getExact(GUARD,exactFamily,cardId,200)).isEqualTo(released);
        assertThat(get(REG,enroll,200,false)).isEqualTo(enrolled);
        assertThat(get(REG,student+"/placements",200,false)).isEqualTo(placements);
        assertThat(get(GUARD,history,200,true)).isEqualTo(attendance);
        assertThat(get(LEARN,answer,200,false)).isEqualTo(answerReceipt);
        assertThat(get(LEARN,work,200,false)).isEqualTo(workBefore);
        assertThat(snapshot(A)).isEqualTo(stable);
        assertThat(snapshot(B)).isEqualTo(peerBefore);
        assertThat(config(A)).isEqualTo(configBefore);
        assertThat(sibling(A)).isEqualTo(siblingsBefore);
        assertThat(external(A)).isEqualTo(initialExternal);
        assertPersistence(caseId,learner,guardInvite,learnerInvite,task,exam,cardId);
        assertEvents();
    }

    private void loadTokens()throws Exception{
        String requested=System.getenv("EDUVERSE_QA_PROFILE_SIGNED");
        if(requested!=null&&(!List.of("true","false").contains(requested)||Boolean.parseBoolean(requested)!=signed))
            throw new IllegalStateException("Signed profile mode mismatch");
        if(!signed){
            if(!tokenFile.isEmpty())throw new IllegalStateException("Signed profile fixture requires signed mode");
            return;
        }
        try{
            // The launcher must create its own disposable synthetic realm and
            // mode-0600 fixture in a private real directory, not a live token.
            Path file=Path.of(tokenFile).toAbsolutePath().normalize();
            if(!file.equals(file.toRealPath())||!file.getParent().getFileName().toString().startsWith("eduverse-school-profiles-")||
                !file.getFileName().toString().equals("bearers.json")||!Files.isRegularFile(file,LinkOption.NOFOLLOW_LINKS)||
                Files.size(file)<1||Files.size(file)>65_536||
                !Files.getPosixFilePermissions(file).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE))||
                !Files.getPosixFilePermissions(file.getParent()).equals(Set.of(PosixFilePermission.OWNER_READ,PosixFilePermission.OWNER_WRITE,PosixFilePermission.OWNER_EXECUTE)))
                throw new IllegalStateException();
            try(var input=Files.newInputStream(file)){tokens=json.readTree(input);}
            if(tokens==null||!tokens.isObject()||tokens.size()!=6||
                List.of("river","sky","grove","curriculum-reviewer","learner","peer").stream().anyMatch(k->!tokens.path(k).isTextual()||
                    !tokens.path(k).asText().matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")))
                throw new IllegalStateException();
        }catch(Exception rejected){throw new IllegalStateException("Missing private disposable signed profile fixture");}
    }
    private String subject(String key){
        int n=ACTORS.indexOf(key)+1;
        if(n<1)throw new IllegalArgumentException("Unknown synthetic actor");
        return signed?new UUID(0xd15c201000004000L,0x8000000000000080L+n).toString():"synthetic-current-lifecycle-"+key;
    }
    private String email(String key){return key+"@example.invalid";}
    private RequestPostProcessor actor(String key){
        if(!signed)return jwt().jwt(t->t.subject(subject(key)).claim("email",email(key)).claim("email_verified",true));
        return request->{request.addHeader("Authorization","Bearer "+tokens.path(key).asText());return request;};
    }
    private JsonNode call(MockHttpServletRequestBuilder request,String key,Object data,int expected,boolean noStore)throws Exception{
        if(key!=null)request.with(actor(key));
        if(data!=null)request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(data));
        var performed=mvc.perform(request).andExpect(status().is(expected));
        if(noStore)performed.andExpect(header().string("Cache-Control","no-store"));
        if(expected>=400){
            String denied=performed.andReturn().getResponse().getContentAsString();
            assertThat(denied.contains(NAME)||denied.contains("Synthetic lifecycle answer.")||denied.contains("Synthetic current report")).isFalse();
            return null;
        }
        if(expected==204)return null;
        return json.readTree(performed.andReturn().getResponse().getContentAsByteArray());
    }
    private JsonNode get(String key,String path,int expected,boolean noStore)throws Exception{
        return call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(path),key,null,expected,noStore);
    }
    private JsonNode getExact(String key,String path,UUID card,int expected)throws Exception{
        return call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(path)
            .header("X-Eduverse-Report-Cursor",card.toString()).header("X-Eduverse-Report-Version","1"),key,null,expected,expected==200);
    }
    private JsonNode put(String key,String path,Object body,int expected,boolean noStore)throws Exception{
        return call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put(path),key,body,expected,noStore);
    }
    private JsonNode post(String key,String path,Object body,int expected)throws Exception{
        return call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(path),key,body,expected,false);
    }
    private static UUID uuid(JsonNode node,String key){return UUID.fromString(node.path(key).asText());}
    private UUID claim(String path,String recipient,String wrong)throws Exception{
        JsonNode invite=call(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(path),REG,
            Map.of("email",email(recipient)),201,true);
        UUID inviteId=uuid(invite,"id");
        String token=invite.path("token").asText();
        assertThat(token.matches("[A-Za-z0-9_-]{43}")&&invite.size()==3).isTrue();
        var body=Map.of("token",token);
        post(wrong,ROOT+"/member-invites/redeem",body,404);
        post(recipient,FOREIGN+"/member-invites/redeem",body,404);
        post(recipient,ROOT+"/member-invites/redeem",body,204);
        post(recipient,ROOT+"/member-invites/redeem",body,404);
        return inviteId;
    }
    private void seed()throws Exception{
        try(var c=db();var p=c.prepareStatement("select (clock_timestamp() at time zone 'Asia/Kolkata')::date");var rows=p.executeQuery()){
            assertThat(rows.next()).isTrue();today=rows.getObject(1,LocalDate.class);
        }
        try(var c=db()){
            for(UUID school:List.of(A,B)){
                boolean target=school.equals(A);
                execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,?,?,'Asia/Kolkata','en-IN',true)",
                    school,target?"synthetic-current-lifecycle":"synthetic-current-lifecycle-peer",target?"Synthetic current school":"Synthetic peer school",target?"#123456":"#654321");
                execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic current year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(90));
                execute(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic current term',?,?)",school,YEAR,TERM,today.minusDays(20),today.plusDays(80));
                for(UUID cls:List.of(CLASS,SIBLING_CLASS))
                    execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A')",school,YEAR,cls,cls.equals(CLASS)?"Synthetic target class":"Synthetic peer class");
                execute(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYNTH','Synthetic subject')",school,YEAR,SUBJECT);
                execute(c,"insert into admission_pipeline(school_id,id,label) values (?,?,'Synthetic current pipeline')",school,PIPELINE);
                execute(c,"insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order) values (?,?,'start','Intake',true,'OPEN',0),(?,?,'review','Review',false,'OPEN',1),(?,?,'admitted','Admitted',false,'ADMITTED',2)",school,PIPELINE,school,PIPELINE,school,PIPELINE);
                execute(c,"insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values (?,?,'start','review'),(?,?,'review','admitted')",school,PIPELINE,school,PIPELINE);
                execute(c,"insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision) values (?,?,?,'source-form','Synthetic admission','Synthetic only',?::jsonb,true,1)",school,FORM,PIPELINE,
                    "[{\"key\":\"program\",\"label\":\"Program\",\"required\":true,\"options\":[\"Day\",\"Other\"]}]");
                execute(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYN-PEER',?)",school,SIBLING,target?"Synthetic sibling":"Synthetic foreign learner");
                execute(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,SIBLING,SIBLING_CLASS);
                execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,subject(target?PEER:GUARD));
                execute(c,"insert into guardian_relationship(school_id,student_id,subject,verified_at) values (?,?,?,clock_timestamp())",school,SIBLING,subject(target?PEER:GUARD));
                // The same-school peer has a valid private learner account in another class.
                if(target)execute(c,"insert into student_account(school_id,student_id,subject) values (?,?,?)",school,SIBLING,subject(PEER));
            }
            grant(c,A,REG,id(21),"admissions.read","admissions.transition","admissions.enroll","students.read","students.create","students.guardians.manage","students.accounts.manage",
                "academics.read","academics.manage","exams.manage","exams.marks.approve","reports.cards.template","reports.cards.approve");
            grant(c,A,TEACH,id(22),"admissions.read","admissions.transition","admissions.decide","academics.assignments.manage","academics.submissions.read",
                "exams.marks.enter","reports.cards.draft");
            grant(c,A,PUB,id(23),"exams.marks.publish","reports.cards.publish");
            execute(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,true),(?,?,?,?,false)",
                A,YEAR,CLASS,subject(TEACH),A,YEAR,CLASS,subject(PUB));
        }
    }
    private void grant(Connection c,UUID school,String actor,UUID role,String... permissions)throws Exception{
        execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,subject(actor));
        execute(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic "+actor);
        execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,subject(actor),role);
        for(String permission:permissions)
            execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private void event(String actor,String action,UUID resource,UUID target,String targetSubject){
        expectedEvents.add(new Event(subject(actor),action,resource,target,targetSubject));
    }
    private void assertEvents()throws Exception{
        List<Event> actual=new ArrayList<>();
        try(var c=db();var p=c.prepareStatement("select actor_subject,action,resource_id,target_resource_id,target_subject from audit_event where school_id=?")){
            p.setObject(1,A);
            try(var rows=p.executeQuery()){
                while(rows.next())actual.add(new Event(rows.getString(1),rows.getString(2),rows.getObject(3,UUID.class),rows.getObject(4,UUID.class),rows.getString(5)));
            }
        }
        assertThat(actual).containsExactlyInAnyOrderElementsOf(expectedEvents);
    }
    private static final List<String> CONFIG=List.of("school_role","role_permission","membership_role","school_module_setting","academic_year","academic_class",
        "academic_term","academic_subject","class_staff","admission_pipeline","admission_stage","admission_transition","public_admission_form");
    private static final List<String> DATA=List.of("school_membership","student","guardian_relationship","student_account","school_member_invite",
        "admission_case","admission_case_history","public_admission_submission","admission_enrollment","student_placement","student_promotion","class_attendance",
        "class_homework","homework_submission","homework_feedback","exam_session","exam_mark_policy","exam_mark","exam_mark_version","exam_mark_delivery",
        "report_card_template","report_card_template_section","school_report_card","school_report_card_revision","school_report_card_review","school_report_attendance_evidence","audit_event");
    private static final List<String> EXTERNAL=List.of("fee_plan","fee_plan_line","fee_invoice","fee_invoice_line","fee_recorded_payment",
        "fee_recorded_payment_reversal","admission_document","admission_document_verdict");
    private static List<String> config(UUID school)throws Exception{
        var list=new ArrayList<String>();
        list.add(scalar(school,"select md5(to_jsonb(s)::text) from school s where id=?"));
        for(String table:CONFIG)list.add(fingerprint(school,table,""));
        return List.copyOf(list);
    }
    private static List<String> external(UUID school)throws Exception{
        var list=new ArrayList<String>();
        for(String table:EXTERNAL)list.add(fingerprint(school,table,""));
        return List.copyOf(list);
    }
    private static List<String> sibling(UUID school)throws Exception{
        var list=new ArrayList<String>();
        list.add(fingerprint(school,"student"," and id='"+SIBLING+"'"));
        for(String table:List.of("guardian_relationship","student_account","student_placement","class_attendance","homework_submission","exam_mark","school_report_card"))
            list.add(fingerprint(school,table," and student_id='"+SIBLING+"'"));
        return List.copyOf(list);
    }
    private static List<String> snapshot(UUID school)throws Exception{
        var list=new ArrayList<String>(config(school));
        list.addAll(external(school));
        for(String table:DATA)list.add(fingerprint(school,table,""));
        return List.copyOf(list);
    }
    private void assertPersistence(UUID caseId,UUID learner,UUID guardInvite,UUID learnerInvite,UUID task,UUID exam,UUID card)throws Exception{
        // Exact composite identity joins across every authored stage, not a count of unrelated rows.
        try(var c=db();var p=c.prepareStatement("""
            select count(*) from admission_case a
            join public_admission_submission sub on (a.school_id,a.id)=(sub.school_id,sub.case_id)
            join admission_enrollment e on (e.school_id,e.case_id)=(a.school_id,a.id)
            join student s on (s.school_id,s.id)=(e.school_id,e.student_id)
            join guardian_relationship g on (g.school_id,g.student_id,g.subject)=(s.school_id,s.id,sub.applicant_subject)
            join school_member_invite gi on (gi.school_id,gi.guardian_student_id,gi.redeemed_subject)=(g.school_id,g.student_id,g.subject)
            join student_account sa on (sa.school_id,sa.student_id)=(s.school_id,s.id)
            join school_member_invite si on (si.school_id,si.student_account_student_id,si.redeemed_subject)=(sa.school_id,sa.student_id,sa.subject)
            join student_placement p on (p.school_id,p.student_id)=(s.school_id,s.id)
            join class_attendance h on (h.school_id,h.year_id,h.class_id,h.student_id)=(p.school_id,p.year_id,p.class_id,p.student_id)
            join class_homework w on (w.school_id,w.year_id,w.class_id)=(p.school_id,p.year_id,p.class_id)
            join homework_submission hw on (hw.school_id,hw.homework_id,hw.student_id)=(w.school_id,w.id,p.student_id)
            join exam_session ex on (ex.school_id,ex.year_id,ex.class_id,ex.term_id,ex.subject_id)=(p.school_id,p.year_id,p.class_id,w.term_id,w.subject_id)
            join exam_mark m on (m.school_id,m.exam_id,m.student_id)=(ex.school_id,ex.id,p.student_id)
            join exam_mark_version v on (v.school_id,v.exam_id,v.student_id,v.version)=(m.school_id,m.exam_id,m.student_id,m.released_version)
            join exam_mark_delivery d on (d.school_id,d.exam_id,d.student_id,d.mark_version)=(v.school_id,v.exam_id,v.student_id,v.version)
            join school_report_card rc on (rc.school_id,rc.year_id,rc.class_id,rc.term_id,rc.student_id)=(p.school_id,p.year_id,p.class_id,w.term_id,p.student_id)
            join school_report_card_review r on (r.school_id,r.card_id)=(rc.school_id,rc.id)
            join school_report_card_revision rv on (rv.school_id,rv.card_id,rv.version)=(rc.school_id,rc.id,r.released_version)
            join school_report_attendance_evidence av on (av.school_id,av.card_id,av.report_version)=(rv.school_id,rv.card_id,rv.version)
            where a.school_id=? and a.id=? and s.id=? and gi.id=? and si.id=? and w.id=? and ex.id=? and rc.id=?
              and a.revision=2 and a.stage_key='admitted' and s.student_number=? and g.revoked_at is null and sa.revoked_at is null
              and gi.redeemed_at is not null and si.redeemed_at is not null and gi.revoked_at is null and si.revoked_at is null
              and sa.subject=? and g.subject=? and sub.submitted_at<=e.enrolled_at and e.enrolled_at<=gi.redeemed_at
              and e.enrolled_at<=si.redeemed_at and gi.redeemed_at<=p.placed_at and si.redeemed_at<=p.placed_at
              and p.year_id=? and p.class_id=? and h.session_date=? and h.status='PRESENT' and h.revision=1
              and w.published and w.revision=1 and hw.revision=1 and hw.answer='Synthetic lifecycle answer.'
              and ex.state='PUBLISHED' and ex.revision=1 and m.revision=3 and m.current_version=1 and m.approved_version=1 and m.released_version=1
              and v.points=77.5 and v.mark_status='SCORED' and d.withdrawn_at is null
              and rc.revision=1 and r.review_revision=2 and r.approved_version=1 and r.released_version=1
              and av.format_version=1 and rv.snapshot->>'studentName'=s.display_name
              and av.term_start=? and av.term_end=?
              and av.digest=sha256(convert_to(concat_ws('|','eduverse.report-card.attendance/v1',rc.school_id,rc.year_id,rc.term_id,
                  rc.class_id,rc.student_id,av.term_start::text,av.term_end::text,av.salt)||chr(10)||h.session_date::text||':PRESENT:1','UTF8'))
              and rv.snapshot->'attendance'='[{"status":"PRESENT","recordedDays":1}]'::jsonb
            """)){
            Object[] args={A,caseId,learner,guardInvite,learnerInvite,task,exam,card,NUMBER,subject(LEARN),subject(GUARD),YEAR,CLASS,today.minusDays(1),today.minusDays(20),today.plusDays(80)};
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getInt(1)).isEqualTo(1);}
        }
        for(String table:List.of("admission_case","public_admission_submission","admission_enrollment","class_homework","homework_submission",
            "class_attendance","exam_session","exam_mark_policy","exam_mark","exam_mark_version","exam_mark_delivery","school_report_card",
            "school_report_card_revision","school_report_card_review","school_report_attendance_evidence"))
            assertThat(scalar(A,"select count(*)::text from "+table+" where school_id=?")).isEqualTo("1");
        assertThat(scalar(A,"select count(*)::text from admission_case_history where school_id=?")).isEqualTo("3");
        try(var c=db();var p=c.prepareStatement("select revision,actor_subject,previous_stage,next_stage from admission_case_history where school_id=? and case_id=? order by revision")){
            p.setObject(1,A);p.setObject(2,caseId);
            try(var rows=p.executeQuery()){
                String[] actors={GUARD,REG,TEACH};
                String[] stages={"start","review","admitted"};
                for(int i=0;i<3;i++){
                    assertThat(rows.next()).isTrue();assertThat(rows.getInt(1)).isEqualTo(i);
                    assertThat(rows.getString(2)).isEqualTo(subject(actors[i]));
                    assertThat(rows.getString(3)).isEqualTo(i==0?null:stages[i-1]);
                    assertThat(rows.getString(4)).isEqualTo(stages[i]);
                }
                assertThat(rows.next()).isFalse();
            }
        }
        try(var c=db();var p=c.prepareStatement("select count(*) from membership_role where school_id=? and subject in (?,?)")){
            p.setObject(1,A);p.setString(2,subject(GUARD));p.setString(3,subject(LEARN));
            try(var rows=p.executeQuery()){assertThat(rows.next()).isTrue();assertThat(rows.getInt(1)).isZero();}
        }
        assertThat(scalar(A,"select count(*)::text from student_promotion where school_id=?")).isEqualTo("0");
    }
    private static String fingerprint(UUID school,String table,String extra)throws Exception{
        return scalar(school,"select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?"+extra);
    }
    private static String scalar(UUID school,String sql)throws Exception{
        try(var c=db();var p=c.prepareStatement(sql)){
            p.setObject(1,school);
            try(var rows=p.executeQuery()){if(!rows.next())throw new AssertionError("Missing snapshot");return rows.getString(1);}
        }
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.executeUpdate();
        }
    }
    private static UUID id(int value){return new UUID(0xa197000000004000L,0x8000000000000000L+value);}
}
