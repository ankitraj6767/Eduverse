package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SubjectGroupsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SubjectGroupsTest {
    static final UUID CEDAR=id(1),WILLOW=id(2),OFF=id(3);
    static final UUID YEAR=id(4),NEXT=id(5),A=id(6),B=id(7),C=id(8),NEXT_SUBJECT=id(9),FOREIGN=id(10),READ_ROLE=id(11),EDIT_ROLE=id(12);
    static final String OWNER="synthetic-group-owner",READER="synthetic-group-reader",BASE_ONLY="synthetic-group-base",
        MANAGE_NO_READ="synthetic-group-manager-no-read",REVOKE="synthetic-group-revoke";
    final String ROOT=path(CEDAR,YEAR);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic principals only");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(UUID school:List.of(CEDAR,WILLOW,OFF)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values('%s','subject-groups-%s','Synthetic subject groups','#164E63','Asia/Kolkata','en-IN',false)
                """.formatted(school,school.toString().substring(34)));
            if(!school.equals(OFF)) execute("""
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%s','subject_groups',true,1)
                """.formatted(school));
            execute("""
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                values('%1$s','%2$s','Synthetic year one','2025-01-01','2025-12-31'),
                      ('%1$s','%3$s','Synthetic year two','2026-01-01','2026-12-31')
                """.formatted(school,YEAR,NEXT));
            grant(school,READ_ROLE,"academics.read","subject_groups.read");
            grant(school,EDIT_ROLE,"academics.manage","subject_groups.manage");
            grant(school,id(13),"academics.read","academics.manage");
            for(String actor:List.of(OWNER,READER,BASE_ONLY,MANAGE_NO_READ,REVOKE))execute(
                "insert into school_membership(school_id,subject) values('%s','%s')".formatted(school,actor));
            for(String actor:List.of(OWNER,READER,REVOKE))assign(school,actor,READ_ROLE);
            for(String actor:List.of(OWNER,MANAGE_NO_READ,REVOKE))assign(school,actor,EDIT_ROLE);
            assign(school,BASE_ONLY,id(13));
        }
        subject(CEDAR,YEAR,A,"SCI","Synthetic science");
        subject(CEDAR,YEAR,B,"DESIGN","Synthetic design");
        subject(CEDAR,YEAR,C,"TECH","Synthetic technology");
        subject(CEDAR,NEXT,NEXT_SUBJECT,"SCI","Synthetic later-year science");
        subject(WILLOW,YEAR,FOREIGN,"SCI","Synthetic other-school science");
    }

    @Test
    void exactScopeAndPrivilegesNoLookupOnUnreviewedGroup()throws Exception{
        mvc.perform(get(ROOT)).andExpect(status().isUnauthorized());
        req(get(path(OFF,YEAR)),OWNER,null).andExpect(status().isForbidden());
        req(put(path(OFF,YEAR)+"/SCOPE"),OWNER,save(0,"Science",A)).andExpect(status().isForbidden());
        req(get(ROOT),BASE_ONLY,null).andExpect(status().isForbidden());
        req(put(ROOT+"/SCOPE"),MANAGE_NO_READ,save(0,"Science",A)).andExpect(status().isForbidden());
        req(put(ROOT+"/SCOPE"),READER,save(0,"Science",A)).andExpect(status().isForbidden());
        req(get(path(CEDAR,id(88))),OWNER,null).andExpect(status().isNotFound());
        req(get(ROOT+"/scope"),OWNER,null).andExpect(status().isBadRequest());
        req(get(ROOT+"/SCOPE"),READER,null).andExpect(status().isNotFound());
        req(put(ROOT+"/SCOPE"),OWNER,save(1,"Question",NEXT_SUBJECT)).andExpect(status().isConflict());
        req(put(ROOT+"/SCOPE"),OWNER,save(1,"Question",A)).andExpect(status().isConflict());

        req(put(ROOT+"/SCOPE"),OWNER,save(0,"Science and design",A,NEXT_SUBJECT)).andExpect(status().isNotFound());
        req(put(ROOT+"/SCOPE"),OWNER,save(0,"Science and design",FOREIGN)).andExpect(status().isNotFound());
        req(put(ROOT+"/SCOPE"),OWNER,save(0,"Science and design",id(88))).andExpect(status().isNotFound());
        assertThat(audits(CEDAR,YEAR,"SCOPE")).isZero();
        req(put(ROOT+"/SCOPE"),OWNER,save(0,"Science and design",B,A)).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.subjects").doesNotExist());
        req(get(ROOT+"/SCOPE"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.subjects[0].id").value(B.toString())).andExpect(jsonPath("$.subjects[1].id").value(A.toString()));
        req(get(path(WILLOW,YEAR)+"/SCOPE"),READER,null).andExpect(status().isNotFound());
        req(get(path(CEDAR,NEXT)+"/SCOPE"),READER,null).andExpect(status().isNotFound());
        req(put(path(CEDAR,NEXT)+"/SCOPE"),OWNER,save(0,"Another year",NEXT_SUBJECT)).andExpect(status().isCreated());
        req(put(path(WILLOW,YEAR)+"/SCOPE"),OWNER,save(0,"Another school",FOREIGN)).andExpect(status().isCreated());
        req(get(path(CEDAR,NEXT)+"/SCOPE"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.subjects[0].id").value(NEXT_SUBJECT.toString()));
        assertThat(audits(CEDAR,YEAR,"SCOPE")).isOne();
    }

    @Test
    void orderedImmutableSelectionExactNoOpAndTerminalRetire()throws Exception{
        String p=ROOT+"/ORDERED";
        req(put(p),OWNER,save(0,"  Cafe\u0301 Science  ",B,A)).andExpect(status().isCreated())
            .andExpect(jsonPath("$.label").value("Café Science"));
        req(put(p),OWNER,save(0,"Café Science",B,A)).andExpect(status().isConflict());
        req(put(p),OWNER,save(1,"Café Science",B,A)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        req(put(p),OWNER,save(1,"Café Science",A,C,B)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        req(post(p+"/retire"),OWNER,revision(1)).andExpect(status().isConflict());
        req(post(p+"/retire"),OWNER,revision(2)).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RETIRED"))
            .andExpect(jsonPath("$.revision").value(3));
        req(put(p),OWNER,save(0,"Cannot reuse",A)).andExpect(status().isConflict());
        req(put(p),OWNER,save(3,"Cannot update",FOREIGN)).andExpect(status().isConflict());
        req(post(p+"/retire"),OWNER,revision(3)).andExpect(status().isConflict());
        req(get(p),READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.state").value("RETIRED"))
            .andExpect(jsonPath("$.subjects[0].id").value(A.toString())).andExpect(jsonPath("$.subjects[1].id").value(C.toString()))
            .andExpect(jsonPath("$.subjects[2].id").value(B.toString())).andExpect(jsonPath("$.revision").value(3));
        assertThat(scalar("""
            select count(*) from school_subject_group_member where school_id='%s' and year_id='%s'
              and code='ORDERED' and version=1 and ordinal=1 and subject_id='%s'
            """.formatted(CEDAR,YEAR,B))).isOne();
        assertThat(audits(CEDAR,YEAR,"ORDERED")).isEqualTo(3);
        req(get(ROOT).param("limit","1").param("after","ORDERED"),READER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[*].subjects").doesNotExist());
    }

    @Test
    void malformedPayloadsCannotCreateSuccessfulAudit()throws Exception{
        String p=ROOT+"/INVALID";
        String valid=save(0,"Science",A);
        var before=scalar("select count(*) from audit_event where school_id='"+CEDAR+"' and action like 'academic.subject-group.%'");
        for(String invalid:List.of(save(0,"Science",A,A),save(0,"Science"),save(0,"X".repeat(81),A),
            save(0,"Link www.example.invalid",A),save(0,"<unsafe>",A),valid+" {}", "null",
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":\"0\""),
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),
            valid.replace("\"expectedRevision\":0","\"expectedRevision\":1,\"expectedRevision\":0"),
            valid.replace("\"label\"","\"arbitraryNote\""),valid.replace(A.toString(),"0-0-0-0-1")))
            req(put(p),OWNER,invalid).andExpect(status().isBadRequest());
        req(post(p+"/retire"),OWNER,"{\"expectedRevision\":2,\"expectedRevision\":1}").andExpect(status().isBadRequest());
        req(get(ROOT).param("limit","101"),READER,null).andExpect(status().isBadRequest());
        assertThat(scalar("select count(*) from audit_event where school_id='"+CEDAR+"' and action like 'academic.subject-group.%'"))
            .isEqualTo(before);
    }

    @Test
    void concurrentCasAndCurrentGrantReproof()throws Exception{
        String p=ROOT+"/RACE";
        req(put(p),OWNER,save(0,"Science",A)).andExpect(status().isCreated());
        try(var pool=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var a=pool.submit(()->{gate(go);return statusOf(req(put(p),OWNER,save(1,"Science and design",B,A)));});
            var b=pool.submit(()->{gate(go);return statusOf(req(put(p),OWNER,save(1,"Science and technology",A,C)));});
            go.countDown();
            assertThat(List.of(a.get(12,TimeUnit.SECONDS),b.get(12,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var statement=blocker.createStatement()){
                statement.execute("select id from school_subject_group where school_id='%s' and year_id='%s' and code='RACE' for update"
                    .formatted(CEDAR,YEAR));
            }
            var pending=pool.submit(()->statusOf(req(put(p),REVOKE,save(2,"Should stay private",A))));
            try{
                var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(System.nanoTime()<until&&!waiting){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%from school_subject_group%'
                         and query ilike '%for update%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue();
                execute("delete from membership_role where school_id='%s' and subject='%s' and role_id='%s'"
                    .formatted(CEDAR,REVOKE,EDIT_ROLE));
            }finally{blocker.rollback();}
            assertThat(pending.get(10,TimeUnit.SECONDS)).isEqualTo(403);
        }
        req(get(p),REVOKE,null).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2));
        assertThat(audits(CEDAR,YEAR,"RACE")).isEqualTo(2);
    }

    @Test
    void databaseKeepsExistingSnapshotSealedAndRejectsForeignSubjectFk()throws Exception{
        var p=ROOT+"/DB-SEAL";
        req(put(p),OWNER,save(0,"Science",A)).andExpect(status().isCreated());
        assertRuntimeDenial("""
            insert into school_subject_group_member(school_id,year_id,code,version,ordinal,subject_id)
            values('%s','%s','DB-SEAL',1,2,'%s')
            """.formatted(CEDAR,YEAR,B),"23514",false);
        assertRuntimeDenial("update school_subject_group_version set label='Tampered' where code='DB-SEAL'","42501",false);
        assertRuntimeDenial("""
            insert into school_subject_group_member(school_id,year_id,code,version,ordinal,subject_id)
            values('%s','%s','DB-SEAL',2,1,'%s')
            """.formatted(CEDAR,YEAR,NEXT_SUBJECT),"23503",true);
        req(get(p),READER,null).andExpect(status().isOk()).andExpect(jsonPath("$.subjects.length()").value(1))
            .andExpect(jsonPath("$.label").value("Science"));
        assertThat(audits(CEDAR,YEAR,"DB-SEAL")).isOne();
    }

    private void assertRuntimeDenial(String sql,String state,boolean seedVersion)throws Exception{
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));
            var s=c.createStatement()){
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+CEDAR+"',true)");
            if(seedVersion) s.execute("""
                insert into school_subject_group_version(school_id,year_id,code,version,label)
                values('%s','%s','DB-SEAL',2,'Synthetic contender')
                """.formatted(CEDAR,YEAR));
            assertThatThrownBy(()->s.executeUpdate(sql)).isInstanceOfSatisfying(SQLException.class,e->assertThat(e.getSQLState()).isEqualTo(state));
            c.rollback();
        }
    }
    private ResultActions req(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static int statusOf(ResultActions a)throws Exception{return a.andReturn().getResponse().getStatus();}
    private String save(long rev,String label,UUID... subjects){
        var node=json.createObjectNode().put("expectedRevision",rev).put("label",label);
        var list=node.putArray("subjectIds");for(UUID id:subjects)list.add(id.toString());
        return node.toString();
    }
    private static String revision(long revision){return "{\"expectedRevision\":"+revision+"}";}
    private static String path(UUID school,UUID year){return "/api/v1/schools/"+school+"/academic-years/"+year+"/subject-groups";}
    private static long audits(UUID school,UUID year,String code)throws Exception{
        return scalar("""
            select count(*) from audit_event a join school_subject_group g on g.school_id=a.school_id and g.id=a.resource_id
             where g.school_id='%s' and g.year_id='%s' and g.code='%s' and a.action like 'academic.subject-group.%%'
            """.formatted(school,year,code));
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static void subject(UUID school,UUID year,UUID id,String code,String label)throws Exception{
        execute("insert into academic_subject(school_id,year_id,id,code,label) values('%s','%s','%s','%s','%s')"
            .formatted(school,year,id,code,label));
    }
    private static void assign(UUID school,String actor,UUID role)throws Exception{
        execute("insert into membership_role values('%s','%s','%s')".formatted(school,actor,role));
    }
    private static void grant(UUID school,UUID role,String... permissions)throws Exception{
        execute("insert into school_role(school_id,id,label) values('%s','%s','Synthetic %s')".formatted(school,role,role));
        for(String perm:permissions)execute("insert into role_permission values('%s','%s','%s')".formatted(school,role,perm));
    }
    private static UUID id(int n){return UUID.fromString("aa910000-0000-0000-0000-%012x".formatted(n));}
    private static void gate(CountDownLatch go)throws Exception{if(!go.await(6,TimeUnit.SECONDS))throw new AssertionError("Synthetic gate");}
}
