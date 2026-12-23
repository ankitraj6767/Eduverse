package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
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
@Import(SelectedAcademicRolloverPreviewTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SelectedAcademicRolloverPreviewTest {
    private static final UUID SOURCE=id(1),NEXT=id(2),LATER=id(3),SOURCE_CLASS=id(4),SIBLING_CLASS=id(5),
        TARGET=id(6),OTHER_TARGET=id(7),LATER_CLASS=id(8),A=id(10),B=id(11),C=id(12),D=id(13),E=id(14),SIBLING=id(15),UNKNOWN=id(16);
    private static final String ACTOR="synthetic-selected-rollover-reviewer",PEER="synthetic-selected-rollover-peer";
    private static final List<String> GRANTS=List.of("academic_rollover.preview","academics.manage","students.read");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic selected rollover identities");};}}
    record Fixture(UUID school,UUID role,String actor){
        String path(UUID sourceClass){return "/api/v1/schools/"+school+"/academic-years/"+SOURCE+
            "/classes/"+sourceClass+"/rollover-preview/selected";}
        String exact(){return path(SOURCE_CLASS);}
        String aggregate(){return exact().substring(0,exact().length()-"/selected".length());}
    }
    @Test void exactKnownSelectionMatchesManualPreviewAndOnlySelectedExceptionReasons()throws Exception{
        var f=fixture(ACTOR,true,GRANTS,false);
        var peer=fixture(PEER,true,GRANTS,true);
        var before=snapshot(f);var peerBefore=snapshot(peer);
        var result=read(f,NEXT,TARGET,List.of(E,C,A,D,B),ACTOR).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString()))
            .andExpect(jsonPath("$.sourceYearId").value(SOURCE.toString())).andExpect(jsonPath("$.sourceClassId").value(SOURCE_CLASS.toString()))
            .andExpect(jsonPath("$.targetYearId").value(NEXT.toString())).andExpect(jsonPath("$.targetClassId").value(TARGET.toString()))
            .andExpect(jsonPath("$.policy").value("manual-next-year-v1")).andExpect(jsonPath("$.targetIsNextYear").value(true))
            .andExpect(jsonPath("$.rows.length()").value(5)).andReturn().getResponse().getContentAsString();
        var data=json.readTree(result);
        var fields=new HashSet<String>();data.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("schoolId","sourceYearId","sourceClassId","targetYearId","targetClassId",
            "schoolDay","policy","targetIsNextYear","rows","counts");
        var expected=Map.of(A,"READY_NEW_PLACEMENT",B,"READY_EXISTING_TARGET_PLACEMENT",
            C,"TARGET_CLASS_CONFLICT",D,"ALREADY_PROMOTED",E,"OTHER_PROMOTION");
        var ids=new ArrayList<UUID>();
        for(var row:data.path("rows")){
            UUID student=UUID.fromString(row.path("studentId").asText());ids.add(student);
            assertThat(row.size()).isEqualTo(2);assertThat(row.path("reason").asText()).isEqualTo(expected.get(student));
            var exact=json.readTree(mvc.perform(get(f.aggregate()+"/students/"+student)
                .queryParam("targetYearId",NEXT.toString()).queryParam("targetClassId",TARGET.toString())
                .with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
            assertThat(exact.path("reason")).isEqualTo(row.path("reason"));
        }
        assertThat(ids).containsExactly(A,B,C,D,E);
        var aggregate=json.readTree(mvc.perform(get(f.aggregate()).queryParam("targetYearId",NEXT.toString()).queryParam("targetClassId",TARGET.toString())
            .with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(data.path("counts")).isEqualTo(aggregate.path("counts"));
        assertThat(result).doesNotContain("Synthetic learner",SIBLING.toString(),UNKNOWN.toString(),"fingerprint","applyAvailable","snapshot");
        read(f,LATER,LATER_CLASS,List.of(A,D),ACTOR).andExpect(status().isOk())
            .andExpect(jsonPath("$.targetIsNextYear").value(false)).andExpect(jsonPath("$.rows[0].reason").value("TARGET_NOT_NEXT_YEAR"))
            .andExpect(jsonPath("$.rows[1].reason").value("OTHER_PROMOTION"));
        read(f,NEXT,TARGET,List.of(C),ACTOR).andExpect(status().isOk())
            .andExpect(jsonPath("$.counts.total").value(1)).andExpect(jsonPath("$.rows[0].reason").value("TARGET_CLASS_CONFLICT"));
        read(peer,NEXT,TARGET,List.of(A),PEER).andExpect(status().isOk()).andExpect(jsonPath("$.rows[0].reason").value("READY_EXISTING_TARGET_PLACEMENT"));
        read(peer,NEXT,TARGET,List.of(A),ACTOR).andExpect(status().isForbidden());
        for(UUID missing:List.of(SIBLING,UNKNOWN)){
            var response=read(f,NEXT,TARGET,List.of(A,missing),ACTOR).andExpect(status().isNotFound())
                .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse().getContentAsString();
            assertThat(response).doesNotContain(A.toString(),missing.toString(),"READY_NEW_PLACEMENT","rows");
        }
        read(f,SOURCE,TARGET,List.of(A),ACTOR).andExpect(status().isNotFound());
        mvc.perform(post(f.path(SIBLING_CLASS)).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content(body(NEXT,TARGET,List.of(A)))).andExpect(status().isNotFound());
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void closedBoundedRequestAndExistingGrantsFailWithoutPartialResults()throws Exception{
        var f=fixture(ACTOR,true,GRANTS,false);var before=snapshot(f);
        var off=fixture(ACTOR,false,GRANTS,false);
        read(off,NEXT,TARGET,List.of(A),ACTOR).andExpect(status().isForbidden());
        for(String grant:GRANTS){
            var no=fixture(ACTOR,true,GRANTS.stream().filter(p->!p.equals(grant)).toList(),false);
            read(no,NEXT,TARGET,List.of(A),ACTOR).andExpect(status().isForbidden());
        }
        mvc.perform(post(f.exact()).contentType(MediaType.APPLICATION_JSON).content(body(NEXT,TARGET,List.of(A))))
            .andExpect(status().isUnauthorized());
        var ordinary=body(NEXT,TARGET,List.of(A));var over=new ArrayList<UUID>();
        for(int n=0;n<51;n++)over.add(id(100+n));
        for(String bad:List.of(body(NEXT,TARGET,List.of()),body(NEXT,TARGET,List.of(A,A)),body(NEXT,TARGET,over),
            body(NEXT,TARGET,List.of(new UUID(0,0))),ordinary.replace(A.toString(),"not-a-canonical-uuid"),
            ordinary.substring(0,ordinary.length()-1)+",\"operationId\":\"synthetic-private-value\"}",
            ordinary.substring(0,ordinary.length()-1)+",\"targetYearId\":\""+NEXT+"\"}",
            ordinary+"{}",ordinary+" ".repeat(4096),
            "{\"targetYearId\":\""+NEXT+"\",\"targetClassId\":\""+TARGET+"\",\"studentIds\":null}")){
            var response=raw(f.exact(),bad,ACTOR).andExpect(status().isBadRequest()).andExpect(header().string("Cache-Control","no-store"))
                .andReturn().getResponse().getContentAsString();
            assertThat(response).doesNotContain(A.toString(),"synthetic-private-value","not-a-canonical-uuid");
        }
        raw(f.exact()+"?unexpected=1",ordinary,ACTOR).andExpect(status().isBadRequest());
        assertThat(snapshot(f)).isEqualTo(before);
    }

    @Test void actualSelectedPromotionReadWaitRechecksCurrentAuthorityBeforeAnyDisclosure()throws Exception{
        for(String lost:List.of("academic_rollover.preview","academics.manage","students.read","membership")){
            var f=fixture(ACTOR,true,GRANTS,false);var before=snapshot(f);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table student_promotion in access exclusive mode");
                var pending=pool.submit(()->read(f,NEXT,TARGET,List.of(A,C,D),ACTOR).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(blocker,"""
                        select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid and l.database=a.datid
                        where l.locktype='relation' and l.relation='student_promotion'::regclass and l.mode='AccessShareLock'
                            and not l.granted and a.usename='edu_app' and a.wait_event_type='Lock'
                            and ?=any(pg_blocking_pids(a.pid))
                        """,pid)==0){
                        if(System.nanoTime()>=deadline)throw new AssertionError("Expected exact selected promotion read lock");
                        Thread.sleep(20);exec(blocker,"select pg_stat_clear_snapshot()");
                    }
                    // Owner-only synthetic change avoids waiting on the native
                    // role key; the final fresh observation must still deny.
                    try(var owner=db()){
                        if(lost.equals("membership"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                        else exec(owner,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),lost);
                    }
                }finally{blocker.rollback();}
                var reply=pending.get(30,TimeUnit.SECONDS);
                assertThat(reply.getStatus()).isEqualTo(403);
                assertThat(reply.getHeader("Cache-Control")).isEqualTo("no-store");
                assertThat(reply.getContentAsString()).doesNotContain(A.toString(),C.toString(),D.toString(),"rows","TARGET_CLASS_CONFLICT");
            }
            assertThat(snapshot(f)).isEqualTo(before);
        }
    }

    private ResultActions read(Fixture f,UUID targetYear,UUID targetClass,List<UUID> selected,String actor)throws Exception{
        return raw(f.exact(),body(targetYear,targetClass,selected),actor);
    }
    private ResultActions raw(String path,String body,String actor)throws Exception{
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private String body(UUID targetYear,UUID targetClass,List<UUID> selected)throws Exception{
        return json.writeValueAsString(Map.of("targetYearId",targetYear,"targetClassId",targetClass,"studentIds",selected));
    }
    private static Fixture fixture(String actor,boolean enabled,List<String> permissions,boolean peer)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            LocalDate today;
            try(var p=c.prepareStatement("select (clock_timestamp() at time zone 'UTC')::date");var r=p.executeQuery()){
                r.next();today=r.getObject(1,LocalDate.class);
            }
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic selected rollover','#164E63','UTC','en-IN',false)",school,"synth-selected-rollover-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',?,1)",school,enabled);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic selection reviewer')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic previous',?,?),(?,?,'Synthetic future',?,?),(?,?,'Synthetic later',?,?)",
                school,SOURCE,today.minusDays(80),today.minusDays(2),school,NEXT,today.plusDays(8),today.plusDays(150),school,LATER,today.plusDays(160),today.plusDays(300));
            for(var item:List.of(List.of(SOURCE,SOURCE_CLASS),List.of(SOURCE,SIBLING_CLASS),List.of(NEXT,TARGET),List.of(NEXT,OTHER_TARGET),List.of(LATER,LATER_CLASS)))
                exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?, 'A')",school,item.get(0),item.get(1),"Synthetic class "+item.get(1));
            for(UUID student:List.of(A,B,C,D,E,SIBLING)){
                exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYN-"+student.toString().substring(24));
                place(c,school,SOURCE,student,student.equals(SIBLING)?SIBLING_CLASS:SOURCE_CLASS);
            }
            if(peer)place(c,school,NEXT,A,TARGET);
            place(c,school,NEXT,B,TARGET);place(c,school,NEXT,C,OTHER_TARGET);
            place(c,school,NEXT,D,TARGET);place(c,school,NEXT,E,OTHER_TARGET);
            exec(c,"insert into student_promotion(school_id,source_year_id,student_id,target_year_id,target_class_id) values (?,?,?,?,?),(?,?,?,?,?)",
                school,SOURCE,D,NEXT,TARGET,school,SOURCE,E,NEXT,OTHER_TARGET);
            exec(c,"insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,SOURCE,SOURCE_CLASS,A,today.minusDays(5));
            c.commit();
        }
        return new Fixture(school,role,actor);
    }
    private static void place(Connection c,UUID school,UUID year,UUID student,UUID clazz)throws Exception{
        exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,year,student,clazz);
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            var result=new ArrayList<String>();
            for(String table:List.of("student","student_placement","student_promotion","class_attendance","exam_mark","fee_invoice","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1510000-0000-4000-8000-%012d".formatted(n));}
}
