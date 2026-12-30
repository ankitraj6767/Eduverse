package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

final class StudentAccountAuthorityTest {
    private static final UUID SCHOOL=new UUID(0,1), STUDENT=new UUID(0,2);
    private static final String ACTOR="synthetic-account-staff";
    private static final String TARGET="select exists(select 1 from student where school_id=:school and id=:student)";
    private static final String LOCK="select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as student_account_lock";

    @Test
    void revocationRechecksCurrentManagementGrantAfterTheExistingAccountLock() {
        var steps=new ArrayList<String>();
        JdbcClient db=sql->{
            boolean locking=LOCK.equals(sql);
            if(!locking&&!TARGET.equals(sql))throw new AssertionError("Unexpected account or audit write");
            var bindings=new ArrayList<List<Object>>();
            return fake(JdbcClient.StatementSpec.class,(statement,method,args)->switch(method.getName()){
                case "param" -> {bindings.add(List.of(args));yield statement;}
                case "query" -> {
                    assertEquals(locking?Integer.class:Boolean.class,args[0]);
                    assertEquals(locking?List.of(List.of("key","eduverse:student-account:"+SCHOOL+":"+STUDENT)):
                        List.of(List.of("school",SCHOOL),List.of("student",STUDENT)),bindings);
                    yield fake(JdbcClient.MappedQuerySpec.class,(query,operation,ignored)->{
                        assertEquals("single",operation.getName());
                        steps.add(locking?"lock":"learner");
                        if(locking)return 1;
                        return true;
                    });
                }
                default -> throw new AssertionError("Unexpected JDBC operation: "+method.getName());
            });
        };
        var schools=new SchoolService(db){
            private int managementChecks;
            @Override void require(String actor,UUID school,String permission){
                assertEquals(ACTOR,actor);
                assertEquals(SCHOOL,school);
                steps.add(permission);
                if("students.accounts.manage".equals(permission)&&++managementChecks==2)
                    throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            }
            @Override void scope(UUID school){
                assertEquals(SCHOOL,school);
                steps.add("scope");
            }
        };

        var service=new StudentAccountService(db,schools);
        var denied=assertThrows(ResponseStatusException.class,()->service.revoke(ACTOR,SCHOOL,STUDENT));
        assertEquals(HttpStatus.FORBIDDEN,denied.getStatusCode());
        assertEquals(List.of("students.read","students.accounts.manage","scope","learner","lock",
            "students.read","students.accounts.manage"),steps);
    }

    @Test
    void managerReadPreservesExactCurrentAccountAndAuthorizedAbsence() {
        for(boolean active:List.of(true,false)){
            var link=new StudentAccountLink("synthetic-linked-account",
                OffsetDateTime.parse("2026-01-01T00:00:00Z"),active);
            var steps=new ArrayList<String>();
            var service=readService(Optional.of(link),new StudentAccountReadBasis(true,true),steps);
            assertEquals(link,service.get(ACTOR,SCHOOL,STUDENT));
            assertEquals(readSteps(),steps);
        }
        var steps=new ArrayList<String>();
        var missing=readService(Optional.empty(),new StudentAccountReadBasis(true,true),steps);
        assertEquals(HttpStatus.NOT_FOUND,
            assertThrows(ResponseStatusException.class,()->missing.get(ACTOR,SCHOOL,STUDENT)).getStatusCode());
        assertEquals(readSteps(),steps);
    }

    @Test
    void managerReadDoesNotReturnAccountOrAbsenceWithoutCurrentJointAuthority() {
        var link=new StudentAccountLink("synthetic-linked-account",
            OffsetDateTime.parse("2026-01-01T00:00:00Z"),true);
        for(Optional<StudentAccountLink> found:List.of(Optional.of(link),Optional.<StudentAccountLink>empty())){
            for(boolean learner:List.of(true,false)){
                var steps=new ArrayList<String>();
                var denied=readService(found,new StudentAccountReadBasis(false,learner),steps);
                assertEquals(HttpStatus.FORBIDDEN,
                    assertThrows(ResponseStatusException.class,()->denied.get(ACTOR,SCHOOL,STUDENT)).getStatusCode());
                assertEquals(readSteps(),steps);
            }
            var steps=new ArrayList<String>();
            var absent=readService(found,new StudentAccountReadBasis(true,false),steps);
            assertEquals(HttpStatus.NOT_FOUND,
                assertThrows(ResponseStatusException.class,()->absent.get(ACTOR,SCHOOL,STUDENT)).getStatusCode());
            assertEquals(readSteps(),steps);
        }
    }

    private static List<String> readSteps(){
        return List.of("students.read","students.accounts.manage","scope","learner","account","current-joint-basis");
    }

    private static StudentAccountService readService(Optional<StudentAccountLink> result,
            StudentAccountReadBasis current,List<String> steps){
        final String accountSql="""
            select subject,linked_at,revoked_at is null as active from student_account
            where school_id=:school and student_id=:student
            """;
        JdbcClient db=sql->{
            boolean learner=TARGET.equals(sql),account=accountSql.equals(sql);
            if(!learner&&!account){
                // The final decision is one exact joint, school-scoped query,
                // not two independently interpreted permission lookups.
                if(!sql.contains("count(distinct rp.permission)=2")
                    ||!sql.contains("m.subject=:actor and m.active")
                    ||!sql.contains("s.id=m.school_id and s.active")
                    ||!sql.contains("rp.permission in ('students.read','students.accounts.manage')")
                    ||!sql.contains("module.module_key=split_part(rp.permission,'.',1)")
                    ||!sql.contains("exists(select 1 from student where school_id=:school and id=:student)"))
                    throw new AssertionError("Unexpected account read or write");
            }
            var bindings=new ArrayList<List<Object>>();
            return fake(JdbcClient.StatementSpec.class,(statement,method,args)->switch(method.getName()){
                case "param" -> {bindings.add(List.of(args));yield statement;}
                case "query" -> {
                    assertEquals(learner?Boolean.class:account?StudentAccountLink.class:StudentAccountReadBasis.class,args[0]);
                    assertEquals(learner||account?List.of(List.of("school",SCHOOL),List.of("student",STUDENT)):
                        List.of(List.of("school",SCHOOL),List.of("actor",ACTOR),List.of("student",STUDENT)),bindings);
                    yield fake(JdbcClient.MappedQuerySpec.class,(query,operation,ignored)->{
                        assertEquals(account?"optional":"single",operation.getName());
                        steps.add(learner?"learner":account?"account":"current-joint-basis");
                        if(learner)return true;
                        if(account)return result;
                        return current;
                    });
                }
                default -> throw new AssertionError("Unexpected JDBC operation: "+method.getName());
            });
        };
        var schools=new SchoolService(db){
            @Override void require(String actor,UUID school,String permission){
                assertEquals(ACTOR,actor);assertEquals(SCHOOL,school);steps.add(permission);
            }
            @Override void scope(UUID school){assertEquals(SCHOOL,school);steps.add("scope");}
        };
        return new StudentAccountService(db,schools);
    }

    private static <T>T fake(Class<T> type,InvocationHandler handler){
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},handler));
    }
}
