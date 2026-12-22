package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@SpringBootTest
@Import(EnrollmentCutoverLockPostgresTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class EnrollmentCutoverLockPostgresTest {
    private static final UUID MAIN=UUID.fromString("ca990010-0000-0000-0000-000000000001");
    private static final UUID PEER=UUID.fromString("ca990010-0000-0000-0000-000000000002");

    @Autowired JdbcClient db;
    @Autowired PlatformTransactionManager tx;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Only synthetic coordination tests");};}
    }

    @Test
    void rejectsOutsideWritableReadCommittedTransactions() {
        assertThatThrownBy(()->EnrollmentCutoverLock.prospectiveWriter(db,MAIN))
            .isInstanceOf(IllegalStateException.class);
        var readOnly=transaction();
        readOnly.setReadOnly(true);
        assertThatThrownBy(()->readOnly.executeWithoutResult(ignored->EnrollmentCutoverLock.transitionWriter(db,MAIN)))
            .isInstanceOf(IllegalStateException.class);
        var repeatable=transaction();
        repeatable.setIsolationLevel(TransactionDefinition.ISOLATION_REPEATABLE_READ);
        assertThatThrownBy(()->repeatable.executeWithoutResult(ignored->EnrollmentCutoverLock.prospectiveWriter(db,MAIN)))
            .isInstanceOf(IllegalStateException.class);
    }

    @Test
    void ordinarySharedWritersCoexistAndExclusiveWaitsOnlyForExactSchool() throws Exception {
        try(var pool=Executors.newFixedThreadPool(2);var blocker=connection()){
            blocker.setAutoCommit(false);
            rawLock(blocker,MAIN,true);
            try{
                assertThat(pool.submit(()->take(MAIN,true)).get(15,TimeUnit.SECONDS)).isTrue();
                var transition=pool.submit(()->take(MAIN,false));
                waitForBlocker(blocker);
                assertThat(pool.submit(()->take(PEER,false)).get(15,TimeUnit.SECONDS)).isTrue();
                assertThat(transition.isDone()).isFalse();
                blocker.rollback();
                assertThat(transition.get(15,TimeUnit.SECONDS)).isTrue();
            }finally{blocker.rollback();}
        }
    }

    @Test
    void sharedWriterWaitsForExclusiveUntilEitherCommitOrRollback() throws Exception {
        for(boolean commit:List.of(true,false)){
            try(var pool=Executors.newFixedThreadPool(2);var blocker=connection()){
                blocker.setAutoCommit(false);
                rawLock(blocker,MAIN,false);
                try{
                    var waiting=pool.submit(()->take(MAIN,true));
                    waitForBlocker(blocker);
                    assertThat(pool.submit(()->take(PEER,true)).get(15,TimeUnit.SECONDS)).isTrue();
                    assertThat(waiting.isDone()).isFalse();
                    if(commit)blocker.commit();else blocker.rollback();
                    assertThat(waiting.get(15,TimeUnit.SECONDS)).isTrue();
                    // A separate transaction can now get the exclusive key.
                    assertThat(pool.submit(()->take(MAIN,false)).get(15,TimeUnit.SECONDS)).isTrue();
                }finally{blocker.rollback();}
            }
        }
    }

    private TransactionTemplate transaction(){
        var template=new TransactionTemplate(tx);
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);
        return template;
    }

    private boolean take(UUID school,boolean shared){
        return Boolean.TRUE.equals(transaction().execute(ignored->{
            if(shared)EnrollmentCutoverLock.prospectiveWriter(db,school);
            else EnrollmentCutoverLock.transitionWriter(db,school);
            return true;
        }));
    }

    private static void rawLock(Connection connection,UUID school,boolean shared)throws Exception{
        var function=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        try(var statement=connection.prepareStatement("select "+function+"(hashtextextended(?,0))")){
            statement.setString(1,"eduverse:enrollment-cutover:"+school);
            statement.execute();
        }
    }

    private static void waitForBlocker(Connection blocker)throws Exception{
        try(var viewer=connection();var statement=viewer.createStatement();var own=blocker.createStatement();
            var result=own.executeQuery("select pg_backend_pid()")){
            result.next();
            var pid=result.getInt(1);
            var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            do {
                try(var rows=statement.executeQuery("select count(*) from pg_stat_activity where "+pid+
                    "=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and lower(wait_event)='advisory' "+
                    "and query like '%enrollment_cutover_lock%'")){
                    rows.next();
                    if(rows.getInt(1)==1)return;
                }
                Thread.sleep(35);
            }while(System.nanoTime()<until);
        }
        throw new AssertionError("Expected enrollment cutover advisory wait was not observed");
    }

    private static Connection connection()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
