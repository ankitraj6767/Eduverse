package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.context.annotation.Primary;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SetupReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SetupReadAuthorityTest {
    private static final String BRAND="schools.brand.configure",MODULE="schools.modules.manage",ACTOR="synthetic-setup-read-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ProjectionBarrier barrier;

    record Fixture(UUID school,UUID role,String grant){
        String path(){return "/api/v1/schools/"+school+(grant.equals(BRAND)?"/branding":"/modules");}
    }

    // The permission and projection statements share base tables. A table
    // lock would also obstruct initial authorization and would not establish
    // this race. Pause only after the real JDBC result has been fetched by
    // the restricted application transaction; execute no substitute query
    // and make no production barrier or database lock change.
    static final class Gate {
        final String grant;
        final CountDownLatch projected=new CountDownLatch(1), release=new CountDownLatch(1);
        Gate(String grant){this.grant=grant;}
    }
    static final class ProjectionBarrier {
        final AtomicReference<Gate> active=new AtomicReference<>();
        JdbcClient wrap(JdbcClient real){
            return sql->{
                String normalized=sql.stripLeading();
                String selected=normalized.startsWith("select slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision")?BRAND:
                    normalized.startsWith("select catalog.module_key as key,coalesce(setting.enabled,catalog.default_enabled) as enabled")?MODULE:null;
                var statement=real.sql(sql);
                return selected==null?statement:statement(statement,real,selected);
            };
        }
        private JdbcClient.StatementSpec statement(JdbcClient.StatementSpec real,JdbcClient client,String selected){
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(proxy,method,args)->{
                    Object result=invoke(real,method,args);
                    if(result instanceof JdbcClient.StatementSpec next)return statement(next,client,selected);
                    if(result instanceof JdbcClient.MappedQuerySpec<?> query)return query(query,client,selected);
                    return result;
                }));
        }
        private Object query(JdbcClient.MappedQuerySpec<?> real,JdbcClient client,String selected){
            return Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                (proxy,method,args)->{
                    Object result=invoke(real,method,args); // Actual DB projection completed.
                    var gate=active.get();
                    if(gate!=null && gate.grant.equals(selected) &&
                            (method.getName().equals("optional")||method.getName().equals("list")) && active.compareAndSet(gate,null)){
                        assertThat(client.sql("select current_user").query(String.class).single()).isEqualTo("edu_app");
                        assertThat(client.sql("show transaction_isolation").query(String.class).single()).isEqualTo("read committed");
                        assertThat(client.sql("show transaction_read_only").query(String.class).single()).isEqualTo("on");
                        gate.projected.countDown();
                        if(!gate.release.await(15,TimeUnit.SECONDS))throw new AssertionError("Synthetic projection barrier timed out");
                    }
                    return result;
                });
        }
        private static Object invoke(Object delegate,Method method,Object[] args)throws Throwable{
            try{return method.invoke(delegate,args);}
            catch(InvocationTargetException e){throw e.getCause();}
        }
    }

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic setup read only");};}
        @Bean ProjectionBarrier projectionBarrier(){return new ProjectionBarrier();}
        @Bean @Primary JdbcClient jdbcClient(DataSource source,ProjectionBarrier barrier){
            return barrier.wrap(JdbcClient.create(source));
        }
    }

    @Test void exactExistingIndependentGrantsPrivateReadAndNoMutation()throws Exception{
        var brand=fixture(BRAND);var modules=fixture(MODULE);
        var brandBefore=stored(brand);var moduleBefore=stored(modules);
        read(brand).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.slug").value("synthetic-setup-"+brand.school()))
            .andExpect(jsonPath("$.displayName").value("Synthetic private setup"))
            .andExpect(jsonPath("$.brandColor").value("#164E63"))
            .andExpect(jsonPath("$.timezone").value("UTC")).andExpect(jsonPath("$.locale").value("en-IN"))
            .andExpect(jsonPath("$.publicEnabled").value(false)).andExpect(jsonPath("$.brandRevision").value(0));
        var response=read(modules).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse();
        var rows=json.readTree(response.getContentAsString());assertThat(rows.isArray()).isTrue();
        var attendance=java.util.stream.StreamSupport.stream(rows.spliterator(),false)
            .filter(row->row.path("key").asText().equals("attendance")).toList();
        assertThat(attendance).hasSize(1);
        assertThat(attendance.getFirst().path("enabled").asBoolean()).isFalse();
        assertThat(attendance.getFirst().path("revision").asLong()).isEqualTo(4);
        mvc.perform(get("/api/v1/schools/"+brand.school()+"/modules").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isForbidden());
        mvc.perform(get("/api/v1/schools/"+modules.school()+"/branding").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isForbidden());
        mvc.perform(get(brand.path()).with(jwt().jwt(j->j.subject("unrelated-setup-reader")))).andExpect(status().isForbidden());
        assertThat(stored(brand)).isEqualTo(brandBefore);assertThat(stored(modules)).isEqualTo(moduleBefore);
    }

    @Test void realPostProjectionCommittedGrantMembershipAndSchoolLossDenyBothReads()throws Exception{
        for(String grant:List.of(BRAND,MODULE))for(String loss:List.of("grant","member","school")){
            var f=fixture(grant);var peer=fixture(grant);var before=stored(f);var peerBefore=stored(peer);
            var gate=new Gate(grant);
            assertThat(barrier.active.compareAndSet(null,gate)).isTrue();
            try(var pool=Executors.newSingleThreadExecutor()){
                var pending=pool.submit(()->read(f).andReturn().getResponse());
                try{
                    assertThat(gate.projected.await(10,TimeUnit.SECONDS)).isTrue();
                    try(var c=owner()){
                        switch(loss){
                            case "grant" -> execute(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),grant);
                            case "member" -> execute(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                            case "school" -> execute(c,"update school set active=false where id=?",f.school());
                            default -> throw new AssertionError(loss);
                        }
                    }
                }finally{
                    barrier.active.compareAndSet(gate,null);gate.release.countDown();
                }
                var denied=pending.get(15,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("Synthetic private setup","brandRevision","attendance");
            }
            read(peer).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"));
            assertThat(stored(f)).isEqualTo(before);
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions read(Fixture f)throws Exception{
        return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(ACTOR))));
    }

    private static Fixture fixture(String grant)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var db=owner()){
            db.setAutoCommit(false);
            execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic private setup','#164E63','UTC','en-IN',false)",school,"synthetic-setup-"+school);
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic exact setup reader')",school,role);
            execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,role);
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance',false,4)",school);
            db.commit();return new Fixture(school,role,grant);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        // Only deliberate access revocation may change active membership or
        // school status; never branding fields, module rows or audit events.
        try(var db=owner()){
            var out=new java.util.ArrayList<String>();
            for(String sql:List.of(
                "select md5(row(slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision)::text) from school where id=?",
                "select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from school_module_setting x where school_id=?",
                "select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from audit_event x where school_id=?")){
                try(var p=db.prepareStatement(sql)){p.setObject(1,f.school());try(var r=p.executeQuery()){assertThat(r.next()).isTrue();out.add(r.getString(1));}}
            }
            return List.copyOf(out);
        }
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
