package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.Mockito.RETURNS_DEEP_STUBS;
import static org.mockito.Mockito.doNothing;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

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
        var db=mock(JdbcClient.class,RETURNS_DEEP_STUBS);
        var schools=mock(SchoolService.class);
        when(db.sql(TARGET).param("school",SCHOOL).param("student",STUDENT).query(Boolean.class).single())
            .thenReturn(true);
        when(db.sql(LOCK).param("key","eduverse:student-account:"+SCHOOL+":"+STUDENT).query(Integer.class).single())
            .thenReturn(1);
        doNothing().doThrow(new ResponseStatusException(HttpStatus.FORBIDDEN))
            .when(schools).require(ACTOR,SCHOOL,"students.accounts.manage");

        var service=new StudentAccountService(db,schools);
        var denied=assertThrows(ResponseStatusException.class,()->service.revoke(ACTOR,SCHOOL,STUDENT));
        assertEquals(HttpStatus.FORBIDDEN,denied.getStatusCode());
        var order=inOrder(schools,db);
        order.verify(schools).require(ACTOR,SCHOOL,"students.read");
        order.verify(schools).require(ACTOR,SCHOOL,"students.accounts.manage");
        order.verify(db).sql(LOCK);
        order.verify(schools).require(ACTOR,SCHOOL,"students.read");
        order.verify(schools).require(ACTOR,SCHOOL,"students.accounts.manage");
        verify(db,never()).sql(argThat(sql->sql.stripLeading().startsWith("update student_account")));
        verify(db,never()).sql(argThat(sql->sql.stripLeading().startsWith("insert into audit_event")));
    }
}
