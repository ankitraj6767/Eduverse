package com.eduverse;

import com.zaxxer.hikari.HikariDataSource;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Bounded Scenario H application-role RLS rehearsal on one observed physical backend.
 * Injected synthetic JWT claims; not genuine signed bearer or complete Scenario H proof.
 */
@SpringBootTest(properties={
    "spring.datasource.hikari.maximum-pool-size=1",
    "spring.datasource.hikari.minimum-idle=1"
})
@AutoConfigureMockMvc
@Import(TenantConnectionReuseTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class TenantConnectionReuseTest {
    private static final UUID A=id(1), B=id(2), SHARED=id(3), B_ONLY=id(4), BOTH_ROLE=id(5), PEER_ROLE=id(6);
    private static final String BOTH="synthetic-reuse-both", PEER="synthetic-reuse-peer", LOCAL="QA-REUSE-001";
    @Autowired MockMvc mvc;
    @Autowired DataSource dataSource;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic request claims only");};}
    }

    @Test void sameApplicationBackendNeverRetainsTenantAcrossSuccessRollbackOrRevocation()throws Exception{
        seed();
        var pool=dataSource.unwrap(HikariDataSource.class);
        assertThat(pool.getMaximumPoolSize()).isEqualTo(1);
        assertThat(pool.getMinimumIdle()).isEqualTo(1);
        int pid=unscopedBackend();

        read(A,SHARED,BOTH,"Synthetic A learner",0);
        sameUnscoped(pid);
        read(B,SHARED,BOTH,"Synthetic B learner",0);
        sameUnscoped(pid);
        // Exact same learner UUID/local number exists in both schools. A new
        // name in A must leave B's distinct record and revision unchanged.
        mvc.perform(put(path(A,SHARED)).with(jwt().jwt(j->j.subject(BOTH)))
            .contentType(MediaType.APPLICATION_JSON).content(revision("Synthetic A changed",0)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.displayName").value("Synthetic A changed")).andExpect(jsonPath("$.revision").value(1));
        sameUnscoped(pid);
        read(B,SHARED,BOTH,"Synthetic B learner",0);
        sameUnscoped(pid);

        // Permitted school, foreign learner id: native transaction establishes
        // the tenant scope before its not-found exception and rollback.
        mvc.perform(get(path(A,B_ONLY)).with(jwt().jwt(j->j.subject(BOTH))))
            .andExpect(status().isNotFound());
        sameUnscoped(pid);
        read(B,B_ONLY,BOTH,"Synthetic B only",0);
        sameUnscoped(pid);
        mvc.perform(put(path(A,SHARED)).with(jwt().jwt(j->j.subject(BOTH)))
            .contentType(MediaType.APPLICATION_JSON).content(revision("Synthetic stale attempt",0)))
            .andExpect(status().isConflict());
        sameUnscoped(pid);
        read(A,SHARED,BOTH,"Synthetic A changed",1);
        sameUnscoped(pid);

        mvc.perform(get(path(A,SHARED)).with(jwt().jwt(j->j.subject(PEER))))
            .andExpect(status().isForbidden());
        sameUnscoped(pid);
        read(B,SHARED,PEER,"Synthetic B learner",0);
        sameUnscoped(pid);
        mvc.perform(get(path(B,SHARED))).andExpect(status().isUnauthorized());
        sameUnscoped(pid);

        // Revoke only A's grant, without changing the presented synthetic
        // JWT. The same actor must still see B but never A through this pool.
        try(var owner=owner()){
            execute(owner,"delete from membership_role where school_id=? and subject=? and role_id=?",A,BOTH,BOTH_ROLE);
        }
        mvc.perform(get(path(A,SHARED)).with(jwt().jwt(j->j.subject(BOTH))))
            .andExpect(status().isForbidden());
        sameUnscoped(pid);
        mvc.perform(put(path(A,SHARED)).with(jwt().jwt(j->j.subject(BOTH)))
            .contentType(MediaType.APPLICATION_JSON).content(revision("Synthetic revoked attempt",1)))
            .andExpect(status().isForbidden());
        sameUnscoped(pid);
        read(B,SHARED,BOTH,"Synthetic B learner",0);
        sameUnscoped(pid);
        try(var owner=owner()){
            assertThat(number(owner,"select count(*) from student where school_id=? and id=? and display_name='Synthetic A changed' and revision=1",A,SHARED)).isEqualTo(1);
            assertThat(number(owner,"select count(*) from student where school_id=? and id=? and display_name='Synthetic B learner' and revision=0",B,SHARED)).isEqualTo(1);
            assertThat(number(owner,"select count(*) from audit_event where school_id=? and resource_id=? and action='student.record.revised' and actor_subject=? and student_record_revision=1",A,SHARED,BOTH)).isEqualTo(1);
            assertThat(number(owner,"select count(*) from audit_event where school_id in (?,?) and action='student.record.revised'",A,B)).isEqualTo(1);
        }
    }

    private int unscopedBackend()throws Exception{
        try(var app=dataSource.getConnection()){
            assertThat(app.getAutoCommit()).isTrue();
            int pid;
            // These checks use the same actual configured application pool,
            // never the migration owner, SET ROLE, or manually cleared GUC.
            try(var s=app.prepareStatement("""
                select pg_backend_pid(), nullif(current_setting('eduverse.school_id',true),''),
                    current_user,session_user,row_security_active('student'::regclass)
                """);var row=s.executeQuery()){
                assertThat(row.next()).isTrue();
                pid=row.getInt(1);
                assertThat(row.getString(2)).isNull();
                assertThat(row.getString(3)).isEqualTo("edu_app");
                assertThat(row.getString(4)).isEqualTo("edu_app");
                assertThat(row.getBoolean(5)).isTrue();
            }
            // No tenant predicate substitutes for policy: both fixture rows
            // share the same UUID, the unscoped app role must see neither.
            assertThat(number(app,"select count(*) from student where id in (?,?)",SHARED,B_ONLY)).isZero();
            return pid;
        }
    }
    private void sameUnscoped(int expected)throws Exception{
        assertThat(unscopedBackend()).isEqualTo(expected);
    }
    private void read(UUID school,UUID student,String actor,String name,long revision)throws Exception{
        var result=mvc.perform(get(path(school,student)).with(jwt().jwt(j->j.subject(actor))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.id").value(student.toString())).andExpect(jsonPath("$.displayName").value(name))
            .andExpect(jsonPath("$.revision").value(revision));
        if(student.equals(SHARED))result.andExpect(jsonPath("$.studentNumber").value(LOCAL));
    }
    private void seed()throws Exception{
        try(var owner=owner()){
            owner.setAutoCommit(false);
            for(var school:List.of(A,B)){
                execute(owner,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic connection reuse school','#164E63','UTC','en-IN',false)",
                    school,"synthetic-pool-reuse-"+school.toString().substring(34));
                execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,?)",
                    school,SHARED,LOCAL,school.equals(A)?"Synthetic A learner":"Synthetic B learner");
                grant(owner,school,BOTH,BOTH_ROLE,List.of("students.read","students.update"));
            }
            execute(owner,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic B only')",B,B_ONLY,"QA-REUSE-002");
            grant(owner,B,PEER,PEER_ROLE,List.of("students.read"));
            owner.commit();
        }
    }
    private static void grant(Connection owner,UUID school,String actor,UUID role,List<String> permissions)throws Exception{
        execute(owner,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(owner,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        execute(owner,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(var permission:permissions)execute(owner,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long number(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a132f0b2-8f27-4018-8000-%012d".formatted(n));}
    private static String path(UUID school,UUID student){return "/api/v1/schools/"+school+"/students/"+student;}
    private static String revision(String name,long revision){return """
        {"displayName":"%s","expectedRevision":%d}
        """.formatted(name,revision);}
}
