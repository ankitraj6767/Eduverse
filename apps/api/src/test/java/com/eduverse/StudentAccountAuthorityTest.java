package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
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

    private static <T>T fake(Class<T> type,InvocationHandler handler){
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(),new Class<?>[]{type},handler));
    }
}
