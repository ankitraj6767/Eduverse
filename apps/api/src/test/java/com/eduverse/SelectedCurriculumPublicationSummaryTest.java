package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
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
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SelectedCurriculumPublicationSummaryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SelectedCurriculumPublicationSummaryTest {
    private static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SIBLING=id(4),OTHER_YEAR=id(5),OTHER_TERM=id(6),
        OTHER_CLASS=id(7),A=id(11),B=id(12),C=id(13),FOREIGN_SUBJECT=id(14),UNKNOWN=id(15);
    private static final String READER="synthetic-objective-summary-reader",PEER="synthetic-objective-summary-peer",
        AUTHOR="synthetic-objective-summary-author",REVIEWER="synthetic-objective-summary-reviewer";
    private static final List<String> READ=List.of("academics.read","curriculum_objectives.read");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic objective summary identities");};}}
    record Fixture(UUID school,UUID role,String reader){
        String root(UUID term,UUID clazz){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+term+"/classes/"+clazz;}
        String scope(UUID clazz,UUID subject){return root(TERM,clazz)+"/subjects/"+subject+"/curriculum-objectives";}
        String summary(){return root(TERM,CLASS)+"/curriculum-objectives/selected-publication-summary";}
    }

    @Test void onlyCurrentPublishedCountForExactSelectedSubjectsNoDraftOrForeignInference()throws Exception{
        var f=fixture(READER,true,READ);var peer=fixture(PEER,true,READ);
        UUID old=draft(f,CLASS,A,0,List.of("Synthetic objective alpha","Synthetic objective beta"));
        visibility(f,CLASS,A,old,1,true);
        UUID newer=draft(f,CLASS,A,2,List.of("Synthetic later objective"));
        draft(f,CLASS,B,0,List.of("Synthetic private draft only"));
        UUID sibling=draft(f,SIBLING,C,0,List.of("Synthetic sibling objective"));
        visibility(f,SIBLING,C,sibling,1,true);
        UUID other=draft(peer,CLASS,A,0,List.of("Synthetic peer one","Synthetic peer two","Synthetic peer three"));
        visibility(peer,CLASS,A,other,1,true);
        var before=snapshot(f);var peerBefore=snapshot(peer);
        var result=read(f,List.of(C,A,B),READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.termId").value(TERM.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
            .andExpect(jsonPath("$.subjects.length()").value(3)).andExpect(jsonPath("$.subjects[0].subjectId").value(A.toString()))
            .andExpect(jsonPath("$.subjects[0].publishedObjectiveCount").value(2))
            .andExpect(jsonPath("$.subjects[1].subjectId").value(B.toString()))
            .andExpect(jsonPath("$.subjects[1].publishedObjectiveCount").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.subjects[2].publishedObjectiveCount").value(org.hamcrest.Matchers.nullValue()))
            .andReturn().getResponse().getContentAsString();
        var body=json.readTree(result);assertThat(body.size()).isEqualTo(5);
        for(var row:body.path("subjects"))assertThat(row.size()).isEqualTo(2);
        assertThat(result).doesNotContain(old.toString(),newer.toString(),AUTHOR,REVIEWER,"Synthetic objective","Synthetic private draft","snapshotId","draftId","authorSubject");
        read(peer,List.of(A),PEER).andExpect(status().isOk()).andExpect(jsonPath("$.subjects[0].publishedObjectiveCount").value(3));
        read(peer,List.of(A),READER).andExpect(status().isForbidden());
        for(UUID missing:List.of(FOREIGN_SUBJECT,UNKNOWN)){
            var denied=read(f,List.of(A,missing),READER).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse().getContentAsString();
            assertThat(denied).doesNotContain(A.toString(),missing.toString(),"subjects","publishedObjectiveCount");
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        visibility(f,CLASS,A,old,3,false);
        read(f,List.of(A,B),READER).andExpect(status().isOk())
            .andExpect(jsonPath("$.subjects[0].publishedObjectiveCount").value(org.hamcrest.Matchers.nullValue()))
            .andExpect(jsonPath("$.subjects[1].publishedObjectiveCount").value(org.hamcrest.Matchers.nullValue()));
        visibility(f,CLASS,A,newer,4,true);
        var after=snapshot(f);
        read(f,List.of(A,B),READER).andExpect(status().isOk()).andExpect(jsonPath("$.subjects[0].publishedObjectiveCount").value(1));
        assertThat(snapshot(f)).isEqualTo(after);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void strictExplicitSelectionAndCurrentTwoGrantsNoDraftFallback()throws Exception{
        var f=fixture(READER,true,READ);var before=snapshot(f);
        for(var grants:List.of(List.of("academics.read"),List.of("curriculum_objectives.read"),List.of("academics.read","curriculum_objectives.draft"))){
            var denied=fixture(READER,true,grants);read(denied,List.of(A),READER).andExpect(status().isForbidden());
        }
        var off=fixture(READER,false,READ);read(off,List.of(A),READER).andExpect(status().isForbidden());
        mvc.perform(post(f.summary()).contentType(MediaType.APPLICATION_JSON).content(body(List.of(A)))).andExpect(status().isUnauthorized());
        var excessive=new ArrayList<UUID>();for(int n=0;n<51;n++)excessive.add(id(100+n));
        var valid=body(List.of(A));
        for(String bad:List.of(body(List.of()),body(List.of(A,A)),body(excessive),body(List.of(new UUID(0,0))),
            valid.replace(A.toString(),A.toString().toUpperCase()),valid.substring(0,valid.length()-1)+",\"unknown\":1}",
            valid.substring(0,valid.length()-1)+",\"subjectIds\":[]}",valid+"{}",valid+" ".repeat(4096))){
            raw(f.summary(),bad,READER).andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"));
        }
        raw(f.summary()+"?unknown=1",valid,READER).andExpect(status().isBadRequest());
        raw(f.root(OTHER_TERM,CLASS)+"/curriculum-objectives/selected-publication-summary",valid,READER).andExpect(status().isNotFound());
        raw(f.root(TERM,OTHER_CLASS)+"/curriculum-objectives/selected-publication-summary",valid,READER).andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void actualPublishedPointerReadWaitRechecksBothGrantsAndActiveMembershipBeforeDisclosure()throws Exception{
        for(String lost:List.of("academics.read","curriculum_objectives.read","membership")){
            var f=fixture(READER,true,READ);UUID p=draft(f,CLASS,A,0,List.of("Synthetic objective"));visibility(f,CLASS,A,p,1,true);
            var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_objective_pointer in access exclusive mode");
                var pending=pool.submit(()->read(f,List.of(A),READER).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(12);
                    while(count(blocker,"""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='school_objective_pointer'::regclass and l.mode='AccessShareLock'
                            and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock'
                            and ?=any(pg_blocking_pids(a.pid))
                        """,pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact curriculum pointer read wait");
                        Thread.sleep(20);exec(blocker,"select pg_stat_clear_snapshot()");
                    }
                    try(var owner=db()){
                        if(lost.equals("membership"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);assertThat(result.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(result.getContentAsString()).doesNotContain("subjects","publishedObjectiveCount",A.toString(),p.toString(),"Synthetic objective");
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions read(Fixture f,List<UUID> subjects,String actor)throws Exception{return raw(f.summary(),body(subjects),actor);}
    private String body(List<UUID> subjects)throws Exception{return json.writeValueAsString(java.util.Map.of("subjectIds",subjects));}
    private ResultActions raw(String path,String body,String actor)throws Exception{
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private UUID draft(Fixture f,UUID clazz,UUID subject,long revision,List<String> objectives)throws Exception{
        var input=json.writeValueAsString(java.util.Map.of("expectedRevision",revision,"objectives",objectives));
        var result=mvc.perform(put(f.scope(clazz,subject)+"/draft").with(jwt().jwt(j->j.subject(AUTHOR)))
            .contentType(MediaType.APPLICATION_JSON).content(input)).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        return UUID.fromString(json.readTree(result).path("snapshotId").asText());
    }
    private void visibility(Fixture f,UUID clazz,UUID subject,UUID snapshot,long revision,boolean publish)throws Exception{
        raw(f.scope(clazz,subject)+(publish?"/publish":"/withdraw"),json.writeValueAsString(java.util.Map.of("snapshotId",snapshot,"expectedRevision",revision)),REVIEWER)
            .andExpect(status().isOk()).andExpect(jsonPath("$.snapshotId").value(snapshot.toString()));
    }

    private static Fixture fixture(String reader,boolean enabled,List<String> permissions)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);var day=LocalDate.of(2028,1,1);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic objective summary','#164E63','UTC','en-IN',false)",school,"synth-objectives-summary-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'curriculum_objectives',?,1)",school,enabled);
            grant(c,school,reader,role,permissions);
            grant(c,school,AUTHOR,UUID.randomUUID(),List.of("academics.read","curriculum_objectives.draft"));
            grant(c,school,REVIEWER,UUID.randomUUID(),List.of("academics.read","curriculum_objectives.publish"));
            for(UUID year:List.of(YEAR,OTHER_YEAR)){
                LocalDate start=year.equals(YEAR)?day:day.plusYears(1);
                exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,?,?)",school,year,"Synthetic year "+year,start,start.plusDays(180));
                exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,?,?,?)",
                    school,year,year.equals(YEAR)?TERM:OTHER_TERM,"Synthetic term",start,start.plusDays(60));
                for(UUID clazz:year.equals(YEAR)?List.of(CLASS,SIBLING):List.of(OTHER_CLASS))
                    exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?, 'A')",school,year,clazz,"Synthetic class "+clazz);
                for(UUID subject:year.equals(YEAR)?List.of(A,B,C):List.of(FOREIGN_SUBJECT))
                    exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,?,?)",school,year,subject,"SYN-"+subject.toString().substring(30),"Synthetic subject");
            }
            c.commit();return new Fixture(school,role,reader);
        }
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,List<String> permissions)throws Exception{
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic objective "+actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String grant:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("school_objective_snapshot","school_objective_pointer","academic_subject","academic_class","academic_term","student_placement","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1550000-0000-4000-8000-%012d".formatted(n));}
}
