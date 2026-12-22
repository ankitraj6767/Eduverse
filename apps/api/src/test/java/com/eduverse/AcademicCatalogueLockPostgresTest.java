package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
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
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(AcademicCatalogueLockPostgresTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AcademicCatalogueLockPostgresTest {
    private static final UUID MAIN=id(1),OTHER=id(2),ROLLBACK=id(6),YEARS=id(7);
    private static final UUID S1=id(8),NEXT=id(10),ROLE=id(17);
    private static final String WRITER="synthetic-catalogue-writer";
    @Autowired MockMvc mvc;
    @Autowired org.springframework.jdbc.core.simple.JdbcClient jdbc;
    @Autowired org.springframework.transaction.PlatformTransactionManager tx;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only injected fixture principals");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(MAIN,OTHER,ROLLBACK,YEARS)) {
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                   values('%1$s','catalogue-key-%2$s','Synthetic catalogue school','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                   ('%1$s','%3$s','Source','2024-01-01','2024-12-31'),('%1$s','%4$s','Next','2025-01-02','2025-12-31');
                insert into school_membership(school_id,subject) values ('%1$s','%5$s');
                insert into school_role(school_id,id,label) values('%1$s','%6$s','Synthetic writer');
                insert into membership_role values('%1$s','%5$s','%6$s');
                insert into role_permission values('%1$s','%6$s','academics.manage');
                """.formatted(school,school.toString().substring(34),S1,NEXT,WRITER,ROLE));
        }
    }

    @Test
    void existingCatalogueWritersWaitOnlyForTheirSchool()throws Exception{
        try(var pool=Executors.newFixedThreadPool(3);var blocker=db()){
            blocker.setAutoCommit(false);
            lock(blocker,MAIN);
            var year=pool.submit(()->mvc.perform(post("/api/v1/schools/"+MAIN+"/academic-years")
                .with(jwt().jwt(j->j.subject(WRITER))).contentType(MediaType.APPLICATION_JSON)
                .content("{\"label\":\"Concurrent year\",\"startsOn\":\"2030-01-01\",\"endsOn\":\"2030-12-31\"}"))
                .andReturn().getResponse().getStatus());
            var classroom=pool.submit(()->writeClass(MAIN));
            try{
                waitForBlockers(blocker,2);
                assertThat(pool.submit(()->writeClass(OTHER)).get(15,TimeUnit.SECONDS)).isEqualTo(201);
            }finally{blocker.rollback();}
            assertThat(year.get(15,TimeUnit.SECONDS)).isEqualTo(201);
            assertThat(classroom.get(15,TimeUnit.SECONDS)).isEqualTo(201);
        }
    }

    @Test
    void sharedGuardUsesFreshReadCommittedSnapshotAfterCommitAndRollback()throws Exception{
        assertThatThrownBy(()->AcademicCatalogueLock.sharedReadCommitted(jdbc,YEARS))
            .isInstanceOf(IllegalStateException.class);
        var invalid=new org.springframework.transaction.support.TransactionTemplate(tx);
        invalid.setIsolationLevel(org.springframework.transaction.TransactionDefinition.ISOLATION_REPEATABLE_READ);
        assertThatThrownBy(()->invalid.executeWithoutResult(ignored->AcademicCatalogueLock.sharedReadCommitted(jdbc,YEARS)))
            .isInstanceOf(IllegalStateException.class);
        for(var commit:List.of(true,false)){
            var school=commit?YEARS:ROLLBACK;
            try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
                blocker.setAutoCommit(false);
                lock(blocker,school);
                try(var statement=blocker.createStatement()){
                    statement.executeUpdate("""
                        insert into academic_year(school_id,id,label,starts_on,ends_on)
                        values('%s','%s','Earlier year','2025-01-01','2025-01-01')
                        """.formatted(school,id(55)));
                }
                var visible=pool.submit(()->{
                    var transaction=new org.springframework.transaction.support.TransactionTemplate(tx);
                    transaction.setIsolationLevel(org.springframework.transaction.TransactionDefinition.ISOLATION_READ_COMMITTED);
                    return transaction.execute(ignored->{
                        jdbc.sql("select set_config('eduverse.school_id',:school,true)").param("school",school.toString()).query(String.class).single();
                        AcademicCatalogueLock.sharedReadCommitted(jdbc,school);
                        return AcademicNextYearPolicy.permits(jdbc,school,java.time.LocalDate.parse("2024-12-31"),NEXT);
                    });
                });
                try{
                    waitForBlockers(blocker,1);
                    if(commit)blocker.commit();else blocker.rollback();
                }finally{blocker.rollback();}
                assertThat(visible.get(15,TimeUnit.SECONDS)).isEqualTo(!commit);
            }
        }
    }

    private int writeClass(UUID school)throws Exception{
        return mvc.perform(post("/api/v1/schools/"+school+"/academic-years/"+S1+"/classes")
            .with(jwt().jwt(j->j.subject(WRITER))).contentType(MediaType.APPLICATION_JSON)
            .content("{\"label\":\"Concurrent class\",\"section\":\"X\"}")).andReturn().getResponse().getStatus();
    }
    private static void waitForBlockers(Connection blocker,int count)throws Exception{
        try(var viewer=db();var statement=viewer.createStatement();var own=blocker.createStatement();
            var result=own.executeQuery("select pg_backend_pid()")){
            result.next();
            var pid=result.getInt(1);
            var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            do{
                try(var rows=statement.executeQuery("select count(*) from pg_stat_activity where "+pid+
                    "=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and lower(wait_event)='advisory' "+
                    "and query like '%academic_catalogue_lock%'")){
                    rows.next();if(rows.getInt(1)==count)return;
                }
                Thread.sleep(35);
            }while(System.nanoTime()<until);
        }
        throw new AssertionError("Expected catalogue waiters were not observed");
    }
    private static void lock(Connection connection,UUID school)throws Exception{
        try(var statement=connection.prepareStatement("select pg_advisory_xact_lock(hashtextextended(?,0))")){
            statement.setString(1,"eduverse:academic-catalogue:"+school);statement.execute();
        }
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static UUID id(int n){return UUID.fromString("ca990000-0000-0000-0000-%012x".formatted(n));}
}
