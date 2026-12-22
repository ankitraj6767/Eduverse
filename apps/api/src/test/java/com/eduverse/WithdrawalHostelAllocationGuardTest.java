package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(WithdrawalHostelAllocationGuardTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class WithdrawalHostelAllocationGuardTest {
    private static final UUID A=id(1),B=id(2),RACE=id(3),YEAR=id(4),OTHER_YEAR=id(5),CLASS=id(6),OTHER_CLASS=id(7),
        BUILDING=id(8),ROOM=id(9),DEST_ROOM=id(10),BED_OLD=id(11),BED_DEFAULT=id(12),BED_SIBLING=id(13),
        BED_FUTURE=id(14),BED_FREE=id(15),BED_DEST=id(16),ROLE=id(17),RESIDENT=id(18),SCHOOL_EXIT=id(19),
        PLACEMENT_EXIT=id(20),DEFAULT=id(21),SIBLING=id(22),FUTURE=id(23),AMBIGUOUS=id(24),EXTRA=id(25),OPERATION=id(26);
    private static final String ACTOR="synthetic-withdrawal-hostel-manager",MANAGE="hostel.allocations.manage";
    private static final String TABLES="school_withdrawal_intent,school_withdrawal_intent_revision,school_withdrawal_approval_evidence";
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic scope only");};}
    }

    @Test void cutoffOnlyBlocksNewAllocationAndPreservesPhysicalTransferRollcallAndRelease()throws Exception{
        fixture((owner,db,allocations,attendance,today)->{
            seed(owner,A,today);seed(owner,B,today);
            execute(owner,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic overlapping year',?,?)",
                A,OTHER_YEAR,today.minusDays(15),today.plusDays(15));
            execute(owner,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Other class','A')",A,OTHER_YEAR,OTHER_CLASS);
            execute(owner,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",A,OTHER_YEAR,AMBIGUOUS,OTHER_CLASS);
            role(owner,true);
            var resident=allocations.allocate(ACTOR,A,RESIDENT,bed(ROOM,BED_OLD));
            role(owner,false);
            approved(owner,A,RESIDENT,id(30),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,DEFAULT,id(31),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,SCHOOL_EXIT,id(32),"SCHOOL",today.minusDays(1),today.minusDays(3));
            approved(owner,A,PLACEMENT_EXIT,id(33),"PLACEMENT",today.minusDays(1),today.minusDays(3));
            approved(owner,A,FUTURE,id(34),"SCHOOL",today.plusDays(2),today.minusDays(1));

            role(owner,true);
            // Default-off writer does not need the inert evidence ACL.
            assertThat(allocations.allocate(ACTOR,A,DEFAULT,bed(ROOM,BED_DEFAULT)).active()).isTrue();
            flags(allocations,true,false);
            expect(503,()->allocations.allocate(ACTOR,A,SIBLING,bed(ROOM,BED_SIBLING)));
            flags(allocations,true,true);
            expect(503,()->allocations.allocate(ACTOR,A,SIBLING,bed(ROOM,BED_SIBLING)));

            // The old resident is physically present and must remain visible
            // to safety staff. Transfer and explicit release never consult the
            // prospective cutoff/ACL, and no automatic vacancy is created.
            assertThat(allocations.staff(ACTOR,A,RESIDENT)).isEqualTo(resident);
            assertThat(allocations.available(ACTOR,A,50,null)).noneMatch(b->b.bedId().equals(BED_OLD));
            assertThat(attendance.roster(ACTOR,A,BUILDING,ROOM,50,null))
                .anyMatch(row->row.allocationId().equals(resident.id())&&row.status().equals("UNMARKED"));
            var marked=attendance.mark(ACTOR,A,BUILDING,ROOM,resident.id(),
                new MarkHostelAttendance(HostelAttendanceStatus.PRESENT,OPERATION,today));
            assertThat(marked.created()).isTrue();
            var originalHistory=attendance.history(ACTOR,A,BUILDING,ROOM,today,50,null);
            assertThat(originalHistory).hasSize(1);
            var moved=allocations.transfer(ACTOR,A,RESIDENT,resident.id(),bed(DEST_ROOM,BED_DEST));
            assertThat(moved.active()).isTrue();
            assertThat(moved.roomId()).isEqualTo(DEST_ROOM);
            assertThat(attendance.roster(ACTOR,A,BUILDING,DEST_ROOM,50,null))
                .anyMatch(row->row.allocationId().equals(moved.id())&&row.status().equals("MARKED_ELSEWHERE"));
            assertThat(attendance.history(ACTOR,A,BUILDING,ROOM,today,50,null)).isEqualTo(originalHistory);
            assertThat(allocations.release(ACTOR,A,RESIDENT,moved.id()).active()).isFalse();
            assertThat(attendance.roster(ACTOR,A,BUILDING,DEST_ROOM,50,null)).isEmpty();
            assertThat(attendance.history(ACTOR,A,BUILDING,ROOM,today,50,null)).isEqualTo(originalHistory);

            role(owner,false);
            execute(owner,"grant select on "+TABLES+" to edu_app");
            var preserved=snapshot(owner,A);
            role(owner,true);
            // A released former resident cannot use the new allocation API
            // as silent re-entry. Other school and placement cutoff cases
            // are independent; overlapping basis fails closed.
            expect(409,()->allocations.allocate(ACTOR,A,RESIDENT,bed(ROOM,BED_FREE)));
            expect(409,()->allocations.allocate(ACTOR,A,SCHOOL_EXIT,bed(ROOM,BED_FREE)));
            expect(409,()->allocations.allocate(ACTOR,A,PLACEMENT_EXIT,bed(ROOM,BED_FREE)));
            expect(409,()->allocations.allocate(ACTOR,A,AMBIGUOUS,bed(ROOM,BED_FREE)));
            expect(404,()->allocations.allocate(ACTOR,A,id(99),bed(ROOM,BED_FREE)));
            expect(404,()->allocations.allocate(ACTOR,A,EXTRA,bed(DEST_ROOM,BED_FREE)));
            role(owner,false);
            assertThat(snapshot(owner,A)).isEqualTo(preserved);
            role(owner,true);

            assertThat(allocations.allocate(ACTOR,A,SIBLING,bed(ROOM,BED_SIBLING)).active()).isTrue();
            assertThat(allocations.allocate(ACTOR,A,FUTURE,bed(ROOM,BED_FUTURE)).active()).isTrue();
            assertThat(allocations.allocate(ACTOR,B,SCHOOL_EXIT,bed(ROOM,BED_OLD)).active()).isTrue();
            // Preserve existing one-active-bed/one-active-resident rules.
            expect(409,()->allocations.allocate(ACTOR,A,EXTRA,bed(ROOM,BED_SIBLING)));
            expect(409,()->allocations.allocate(ACTOR,A,SIBLING,bed(ROOM,BED_FREE)));
            role(owner,false);
            assertThat(count(owner,"select count(*) from hostel_allocation where school_id=?",A)).isEqualTo(5);
            assertThat(count(owner,"select count(*) from hostel_allocation where school_id=? and released_at is null",A)).isEqualTo(3);
            assertThat(count(owner,"select count(*) from hostel_allocation where school_id=? and student_id=? and released_at is not null",A,RESIDENT)).isEqualTo(2);
            assertThat(count(owner,"select count(*) from hostel_allocation where school_id=?",B)).isEqualTo(1);
            assertThat(count(owner,"select count(*) from hostel_resident_attendance where school_id=? and allocation_id=? and status='PRESENT'",A,resident.id())).isEqualTo(1);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='hostel.allocation.created'",A)).isEqualTo(5);
            assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='hostel.allocation.released'",A)).isEqualTo(2);
        });
    }

    @Test void actualCutoverWaitBeforeHostelModuleAndLateStudentFkRevocationRollsBackAllocation()throws Exception{
        // Committed exact disposable synthetic setup for genuine competing
        // connections. Temporary worker ACL and attempted writes never commit.
        try(var setup=owner()){
            setup.setAutoCommit(false);seed(setup,RACE,LocalDate.now(ZoneOffset.UTC));setup.commit();
        }
        try{
            List<String> before;
            try(var owner=owner()){before=snapshot(owner,RACE);}
            try(var gate=owner();var student=owner();var worker=Executors.newSingleThreadExecutor()){
                gate.setAutoCommit(false);student.setAutoCommit(false);
                execute(gate,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:enrollment-cutover:"+RACE);
                execute(student,"select id from student where school_id=? and id=? for update",RACE,SIBLING);
                var pending=worker.submit(()->{
                    try(var owner=owner()){
                        var ds=new SingleConnectionDataSource(owner,true);
                        var denied=assertThrows(ResponseStatusException.class,()->transaction(ds).executeWithoutResult(status->{
                            try{
                                try{
                                    execute(owner,"grant select on "+TABLES+" to edu_app");role(owner,true);
                                }catch(Exception failure){throw new IllegalStateException(failure);}
                                var db=JdbcClient.create(ds);
                                var service=new HostelAllocationService(db,new SchoolService(db));
                                flags(service,true,true);
                                service.allocate(ACTOR,RACE,SIBLING,bed(ROOM,BED_SIBLING));
                            }finally{status.setRollbackOnly();}
                        }));
                        return denied.getStatusCode().value();
                    }
                });
                try{
                    await(gate,"enrollment_cutover_lock");
                    assertThat(count(gate,"select case when pg_try_advisory_xact_lock(hashtextextended(?,0)) then 1 else 0 end",
                        "eduverse:school-module:"+RACE+":hostel")).isEqualTo(1);
                    // Destination locks must not be held while waiting on the gate.
                    assertThat(count(gate,"select count(*) from (select id from hostel_bed where school_id=? and building_id=? and room_id=? and id=? for update nowait) x",
                        RACE,BUILDING,ROOM,BED_SIBLING)).isEqualTo(1);
                    gate.rollback();
                    await(student,"insert into hostel_allocation");
                    try(var admin=owner()){
                        execute(admin,"delete from role_permission where school_id=? and role_id=? and permission=?",RACE,ROLE,MANAGE);
                    }
                }finally{gate.rollback();student.rollback();}
                assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }
            try(var owner=owner()){
                assertNoSelect(owner);
                assertThat(snapshot(owner,RACE)).isEqualTo(before);
                assertThat(count(owner,"select count(*) from hostel_allocation where school_id=?",RACE)).isZero();
                assertThat(count(owner,"select count(*) from audit_event where school_id=?",RACE)).isZero();
            }
        }finally{
            try(var owner=owner()){
                owner.setAutoCommit(false);
                for(String table:List.of("hostel_bed","hostel_room","hostel_building","membership_role","role_permission","school_role",
                        "school_membership","student_placement","student","academic_class","academic_year","school_module_setting"))
                    execute(owner,"delete from "+table+" where school_id=?",RACE);
                execute(owner,"delete from school where id=?",RACE);owner.commit();
            }
        }
    }

    @FunctionalInterface interface Work {
        void run(Connection owner,JdbcClient db,HostelAllocationService allocations,HostelAttendanceService attendance,LocalDate today)throws Exception;
    }
    private void fixture(Work work)throws Exception{
        try(var owner=owner()){
            assertNoSelect(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            transaction(ds).executeWithoutResult(status->{
                try{
                    var db=JdbcClient.create(ds);var schools=new SchoolService(db);
                    var allocations=new HostelAllocationService(db,schools);var attendance=new HostelAttendanceService(db,schools);
                    LocalDate today=db.sql("select (clock_timestamp() at time zone 'UTC')::date").query(LocalDate.class).single();
                    work.run(owner,db,allocations,attendance,today);
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoSelect(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }
    private static TransactionTemplate transaction(SingleConnectionDataSource ds){
        var template=new TransactionTemplate(new DataSourceTransactionManager(ds));
        template.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return template;
    }
    private static NewHostelAllocation bed(UUID room,UUID bed){return new NewHostelAllocation(BUILDING,room,bed);}
    private static void flags(HostelAllocationService service,boolean local,boolean cross){
        ReflectionTestUtils.setField(service,"withdrawalHostelGuardEnabled",local);
        ReflectionTestUtils.setField(service,"withdrawalCrossDomainGatesApproved",cross);
    }
    private static void expect(int status,Runnable action){
        var denied=assertThrows(ResponseStatusException.class,action::run);
        assertThat(denied.getStatusCode().value()).isEqualTo(status);
    }
    private static void role(Connection db,boolean app)throws Exception{execute(db,app?"set local role edu_app":"reset role");}
    private static void seed(Connection db,UUID school,LocalDate today)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic hostel cutoff','#164E63','UTC','en-IN',false)",
            school,"synthetic-withdrawal-hostel-"+school.toString().substring(34));
        execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,today.minusDays(30),today.plusDays(30));
        execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
        for(UUID student:List.of(RESIDENT,SCHOOL_EXIT,PLACEMENT_EXIT,DEFAULT,SIBLING,FUTURE,AMBIGUOUS,EXTRA)){
            execute(db,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic learner')",school,student,"SYNTH-"+student.toString().substring(34));
            execute(db,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,CLASS);
        }
        execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
        execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic hostel manager')",school,ROLE);
        for(String grant:List.of(MANAGE,"students.read","hostel.attendance.read","hostel.attendance.manage"))
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,ROLE,grant);
        execute(db,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
        execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'hostel',true,1)",school);
        execute(db,"insert into hostel_building(school_id,id,code,label) values (?,?,'SYNTH','Synthetic building')",school,BUILDING);
        execute(db,"insert into hostel_room(school_id,building_id,id,code,label,floor_label,capacity) values (?,?,?,'A','Room A','1',5),(?,?,?,'B','Room B','1',1)",
            school,BUILDING,ROOM,school,BUILDING,DEST_ROOM);
        int n=0;
        for(UUID bed:List.of(BED_OLD,BED_DEFAULT,BED_SIBLING,BED_FUTURE,BED_FREE))
            execute(db,"insert into hostel_bed(school_id,building_id,room_id,id,code) values (?,?,?,?,?)",school,BUILDING,ROOM,bed,"BED-"+(++n));
        execute(db,"insert into hostel_bed(school_id,building_id,room_id,id,code) values (?,?,?,?,'DEST')",school,BUILDING,DEST_ROOM,BED_DEST);
    }
    private static void approved(Connection db,UUID school,UUID student,UUID intent,String kind,LocalDate effective,LocalDate reviewed)throws Exception{
        boolean placement=kind.equals("PLACEMENT");UUID key=placement?YEAR:student;
        execute(db,"insert into school_withdrawal_intent(school_id,student_id,id,scope,scope_key,year_id,class_id) values (?,?,?,?,?,?,?)",
            school,student,intent,kind,key,placement?YEAR:null,placement?CLASS:null);
        var recorded=reviewed.atTime(10,0).atOffset(ZoneOffset.UTC);
        execute(db,"""
            insert into school_withdrawal_intent_revision(school_id,student_id,intent_id,revision,prior_revision,
                author_subject,reviewed_on,reviewed_timezone,recorded_at,effective_on,effective_onset)
            values (?,?,?,1,null,'synthetic-author',?,'UTC',?,?,?)
            """,school,student,intent,reviewed,recorded,effective,effective.atStartOfDay().atOffset(ZoneOffset.UTC));
        execute(db,"""
            insert into school_withdrawal_approval_evidence(school_id,student_id,intent_id,id,scope,scope_key,intent_revision,
                author_subject,reviewed_on,reviewed_timezone,intent_recorded_at,reviewer_subject,approved_at)
            values (?,?,?,?,?,?,1,'synthetic-author',?,'UTC',?,'synthetic-reviewer',?)
            """,school,student,intent,UUID.randomUUID(),kind,key,reviewed,recorded,reviewed.atTime(12,0).atOffset(ZoneOffset.UTC));
    }
    private static List<String> snapshot(Connection db,UUID school)throws Exception{
        var state=new ArrayList<String>();
        for(String table:List.of("hostel_allocation","hostel_resident_attendance","audit_event"))
            try(var p=db.prepareStatement("select coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                p.setObject(1,school);try(var rows=p.executeQuery()){rows.next();state.add(rows.getString(1));}
            }
        return List.copyOf(state);
    }
    private static void await(Connection blocker,String part)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+part+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected PG wait: "+part);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static void assertNoSelect(Connection db)throws Exception{
        for(String table:TABLES.split(","))assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,'SELECT')",table)).isZero();
    }
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a127f00a-8f27-4018-8000-%012d".formatted(n));}
}
