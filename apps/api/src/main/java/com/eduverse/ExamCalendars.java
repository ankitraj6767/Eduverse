package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class ExamCalendars {
    private final ExamCalendarService exams;
    ExamCalendars(ExamCalendarService exams) { this.exams=exams; }

    @GetMapping("/exam-sessions")
    List<ExamSession> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return exams.list(SchoolDirectory.subject(jwt),school,limit,after);
    }

    @GetMapping("/exam-sessions/{id}")
    ResponseEntity<ExamSession> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,HttpServletRequest request) {
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(exams.read(SchoolDirectory.subject(jwt),school,id));
    }

    @PostMapping("/exam-sessions")
    ResponseEntity<ExamSession> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewExam body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(exams.create(SchoolDirectory.subject(jwt),school,body));
    }

    @PutMapping("/exam-sessions/{id}/state")
    ResponseEntity<ExamSession> change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody ExamState body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(exams.change(SchoolDirectory.subject(jwt),school,id,body));
    }

    @GetMapping("/my-exams")
    List<PersonalExam> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return exams.mine(SchoolDirectory.subject(jwt),school,limit,after);
    }
}

record ExamSession(UUID id,UUID yearId,UUID termId,UUID classId,UUID subjectId,String classLabel,String section,
                   String subjectLabel,String title,LocalDate examOn,String startsAt,String endsAt,String room,
                   String state,long revision) {}
record PersonalExam(UUID id,String classLabel,String section,String subjectLabel,String title,LocalDate examOn,
                    String startsAt,String endsAt,String room) {}
record NewExam(@NotNull UUID yearId,@NotNull UUID termId,@NotNull UUID classId,@NotNull UUID subjectId,
              @NotBlank @Size(max=140) String title,@NotNull LocalDate examOn,
              @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String startsAt,
              @NotBlank @Pattern(regexp="^([01][0-9]|2[0-3]):[0-5][0-9]$") String endsAt,@Size(max=100) String room) {}
record ExamState(@NotBlank @Pattern(regexp="DRAFT|PUBLISHED|CANCELLED") String state,
                 @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class ExamCalendarService {
    private static final String MANAGE="exams.manage";
    private static final String READ="exams.read";
    private static final String COLUMNS="""
        select e.id,e.year_id,e.term_id,e.class_id,e.subject_id,c.label as class_label,c.section,
               u.label as subject_label,e.title,e.exam_on,e.starts_minute,e.ends_minute,e.room,e.state,e.revision
        from exam_session e join academic_class c on c.school_id=e.school_id and c.id=e.class_id and c.year_id=e.year_id
        join academic_subject u on u.school_id=e.school_id and u.year_id=e.year_id and u.id=e.subject_id
        where e.school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.personal-exam-schedule-guard-enabled:false}")
    private boolean withdrawalPersonalExamScheduleGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    private static final int MAX_FEED_SCOPES=128;
    ExamCalendarService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<ExamSession> list(String actor,UUID school,int limit,UUID after) {
        access(actor,school,false);
        var query=db.sql(COLUMNS+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(ExamCalendarService::map).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamSession read(String actor,UUID school,UUID id) {
        access(actor,school,false);
        var exact=find(school,id);
        authorize(actor,school,false);
        return exact;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamSession create(String actor,UUID school,NewExam body) {
        return createWithProof(actor,school,body,UUID.randomUUID(),UUID.randomUUID(),()->authorize(actor,school,true));
    }

    // The reviewed replacement caller holds the same native target resource
    // locks and exact original row. Legacy creation keeps its random IDs.
    ExamSession createWithId(String actor,UUID school,NewExam body,UUID id,UUID auditId){
        return createWithProof(actor,school,body,id,auditId,()->{});
    }

    private ExamSession createWithProof(String actor,UUID school,NewExam body,UUID id,UUID auditId,Runnable current){
        access(actor,school,true);
        var prepared=prepareReplacementTarget(school,body,null,current);
        current.run();
        db.sql("""
            insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key)
            values(:school,:year,:term,:class,:subject,:id,:title,:day,:start,:end,:room,:room_key)
            """).param("school",school).param("year",body.yearId()).param("term",body.termId()).param("class",body.classId())
            .param("subject",body.subjectId()).param("id",id).param("title",body.title().strip()).param("day",body.examOn())
            .param("start",prepared.start()).param("end",prepared.end()).param("room",prepared.room()).param("room_key",prepared.canonical()).update();
        current.run();
        auditWithId(actor,school,id,"exams.session.created",auditId);
        current.run();
        ExamSession exact;
        try{exact=find(school,id);}catch(ResponseStatusException missing){current.run();throw missing;}
        current.run();
        return exact;
    }

    private record PreparedExam(int start,int end,String room,String canonical){}
    // Reuse the exact native term/class/subject, published closure and
    // class/room overlap checks. Only the reviewed caller may exclude the
    // still-unmodified original draft when reviewing its replacement.
    void validateReplacementTarget(UUID school,NewExam body,UUID exclude){prepareReplacementTarget(school,body,exclude);}
    private PreparedExam prepareReplacementTarget(UUID school,NewExam body,UUID exclude){
        return prepareReplacementTarget(school,body,exclude,()->{});
    }

    private PreparedExam prepareReplacementTarget(UUID school,NewExam body,UUID exclude,Runnable current){
        int start=minutes(body.startsAt()),end=minutes(body.endsAt());
        if(end<=start) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var term=db.sql("""
            select id,label,starts_on,ends_on from academic_term
            where school_id=:school and year_id=:year and id=:term
            """).param("school",school).param("year",body.yearId()).param("term",body.termId())
            .query(AcademicTerm.class).optional();
        current.run();
        var exactTerm=term.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.examOn().isBefore(exactTerm.startsOn()) || body.examOn().isAfter(exactTerm.endsOn()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean exists=db.sql("""
            select exists(select 1 from academic_class c join academic_subject s on s.school_id=c.school_id and s.year_id=c.year_id
                where c.school_id=:school and c.year_id=:year and c.id=:class and s.id=:subject)
            """).param("school",school).param("year",body.yearId()).param("class",body.classId()).param("subject",body.subjectId())
            .query(Boolean.class).single();
        current.run();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        boolean closed=SchoolCalendarService.closed(db,school,body.yearId(),body.classId(),body.examOn());
        current.run();
        if(closed) throw new ResponseStatusException(HttpStatus.LOCKED,"Published school calendar closure blocks this exam date");
        String room=body.room()==null||body.room().isBlank()?null:body.room().strip();
        String canonical=room==null?null:room.toLowerCase(Locale.ROOT);
        if(canonical!=null && canonical.length()>100) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        lock(school,body.examOn(),"class:"+body.classId());
        current.run();
        if(canonical!=null) {
            lock(school,body.examOn(),"room:"+canonical);
            current.run();
        }
        var overlap=db.sql("""
            select exists(select 1 from exam_session where school_id=:school and exam_on=:day and state<>'CANCELLED'
                and starts_minute<:end and ends_minute>:start and (class_id=:class or room_key=:room)
            """+(exclude==null?"":" and id<>:exclude")+")").param("school",school).param("day",body.examOn()).param("end",end).param("start",start)
            .param("class",body.classId()).param("room",canonical);
        if(exclude!=null)overlap.param("exclude",exclude);
        boolean overlapping=overlap.query(Boolean.class).single();
        current.run();
        if(overlapping)throw new ResponseStatusException(HttpStatus.CONFLICT);
        return new PreparedExam(start,end,room,canonical);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamSession change(String actor,UUID school,UUID id,ExamState body) {
        access(actor,school,true);
        var existing=find(school,id);
        if(existing.state().equals("CANCELLED")) throw new ResponseStatusException(HttpStatus.CONFLICT);
        // Publication may wait on the existing shared calendar policy lock.
        // Only the same current exams.manage authority can perform the CAS.
        requirePublicationOpen(actor,school,existing,body.state());
        int count=db.sql("""
            update exam_session set state=:state,revision=revision+1
            where school_id=:school and id=:id and state<>'CANCELLED' and revision=:expected
            """).param("school",school).param("id",id).param("state",body.state()).param("expected",body.expectedRevision()).update();
        authorize(actor,school,true);
        if(count==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        requirePublicationOpen(actor,school,existing,body.state());
        audit(actor,school,id,"exams.session."+body.state().toLowerCase(Locale.ROOT));
        var current=find(school,id);
        if(!sameExamScope(existing,current)||current.revision()!=body.expectedRevision()+1||!current.state().equals(body.state()))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        // The audit can wait separately. Recheck the unchanged publish-only
        // closure rule and current permission before committing state + audit.
        requirePublicationOpen(actor,school,current,body.state());
        return current;
    }

    private void requirePublicationOpen(String actor,UUID school,ExamSession exact,String state){
        boolean closed=state.equals("PUBLISHED")&&SchoolCalendarService.closed(db,school,exact.yearId(),exact.classId(),exact.examOn());
        // The closure predicate may wait. Never disclose it to a caller
        // whose exact current management authority has since been lost.
        authorize(actor,school,true);
        if(closed)
            throw new ResponseStatusException(HttpStatus.LOCKED,"Published school calendar closure blocks exam publication");
    }

    private static boolean sameExamScope(ExamSession before,ExamSession after){
        return before.id().equals(after.id())&&before.yearId().equals(after.yearId())&&before.termId().equals(after.termId())&&
            before.classId().equals(after.classId())&&before.subjectId().equals(after.subjectId())&&before.title().equals(after.title())&&
            before.examOn().equals(after.examOn())&&before.startsAt().equals(after.startsAt())&&before.endsAt().equals(after.endsAt())&&
            java.util.Objects.equals(before.room(),after.room());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<PersonalExam> mine(String actor,UUID school,int limit,UUID after) {
        schools.scope(school);
        boolean member=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!member) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(withdrawalPersonalExamScheduleGuardEnabled)EnrollmentCutoverLock.prospectiveWriter(db,school);
        SchoolModuleService.lock(db,school,"exams",true);
        boolean enabled=db.sql("""
            select coalesce(overrides.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting overrides on overrides.school_id=:school
                and overrides.module_key=catalog.module_key where catalog.module_key='exams'
            """).param("school",school).query(Boolean.class).single();
        if(!enabled) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(withdrawalPersonalExamScheduleGuardEnabled)return guardedMine(actor,school,limit,after);
        var sql=COLUMNS+"""
            and e.state='PUBLISHED' and exists (
                select 1 from student_placement p
                where p.school_id=e.school_id and p.year_id=e.year_id and p.class_id=e.class_id
                  and (exists(select 1 from student_account a where a.school_id=p.school_id and a.student_id=p.student_id
                        and a.subject=:actor and a.revoked_at is null)
                    or exists(select 1 from guardian_relationship g where g.school_id=p.school_id and g.student_id=p.student_id
                        and g.subject=:actor and g.revoked_at is null)))
            """;
        var query=db.sql(sql+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query((result,index)->new PersonalExam(result.getObject("id",UUID.class),result.getString("class_label"),
            result.getString("section"),result.getString("subject_label"),result.getString("title"),
            result.getObject("exam_on",LocalDate.class),clock(result.getInt("starts_minute")),
            clock(result.getInt("ends_minute")),result.getString("room"))).list();
    }

    // Personal examination schedule includes arbitrary historical dates.
    // Only exam_on >= current school day is prospective here; exact released
    // results, PDFs, past schedule rows and staff flows remain independent.
    // The current actor can have multiple linked learners. Filter authorized
    // scopes before UUID keyset pagination, never after the returned limit.
    private record PersonalFeedClock(LocalDate schoolDay,String timezone,OffsetDateTime observedAt){}
    private record PersonalFeedLink(UUID studentId,String linkKind,OffsetDateTime linkedAt){}
    private record PersonalFeedScope(UUID studentId,UUID yearId,UUID classId,String linkKind,OffsetDateTime linkedAt){}
    private record PersonalFeedEvidence(PersonalFeedScope scope,WithdrawalParticipationEvidence.ScheduleWindow window){}
    private record PersonalFeedProof(PersonalFeedClock clock,List<PersonalFeedLink> links,List<PersonalFeedEvidence> evidence){
        boolean sameBasis(PersonalFeedProof other){
            return clock.schoolDay().equals(other.clock.schoolDay())&&clock.timezone().equals(other.clock.timezone())&&
                links.equals(other.links)&&evidence.equals(other.evidence);
        }
    }

    private List<PersonalExam> guardedMine(String actor,UUID school,int limit,UUID after){
        var proof=personalFeedProof(actor,school);
        var allowed=proof.evidence().stream().filter(row->row.window().observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF).toList();
        // Every row below has verified exact placement and immutable date
        // cutoff observation. Distinct learner/scope/link-generation values
        // are parameters, never SQL fragments from the request or database.
        StringBuilder values=new StringBuilder("with allowed(student_id,year_id,class_id,link_kind,linked_at,cutoff) as (");
        if(allowed.isEmpty())values.append("select null::uuid,null::uuid,null::uuid,null::text,null::timestamptz,null::date where false");
        else{
            values.append("values ");
            for(int i=0;i<allowed.size();i++){
                if(i!=0)values.append(",");
                values.append("(cast(:s").append(i).append(" as uuid),cast(:y").append(i).append(" as uuid),cast(:c").append(i)
                    .append(" as uuid),cast(:k").append(i).append(" as text),cast(:l").append(i)
                    .append(" as timestamptz),cast(:d").append(i).append(" as date))");
            }
        }
        values.append(") ");
        var query=db.sql(values+COLUMNS+"""
            and e.state='PUBLISHED'
            and exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and s.timezone=:zone
                  and (statement_timestamp() at time zone s.timezone)::date=:day)
            and exists(select 1 from school_module_catalog c
                left join school_module_setting pref on pref.school_id=:school and pref.module_key=c.module_key
                where c.module_key='exams' and coalesce(pref.enabled,c.default_enabled))
            and exists(
                select 1 from student_placement p
                where p.school_id=e.school_id and p.year_id=e.year_id and p.class_id=e.class_id
                  and (
                    (e.exam_on<:day and (
                        exists(select 1 from student_account a where a.school_id=p.school_id and a.student_id=p.student_id
                            and a.subject=:actor and a.revoked_at is null)
                        or exists(select 1 from guardian_relationship g where g.school_id=p.school_id and g.student_id=p.student_id
                            and g.subject=:actor and g.revoked_at is null)
                    ))
                    or (e.exam_on>=:day and exists(
                        select 1 from allowed f
                        where f.student_id=p.student_id and f.year_id=p.year_id and f.class_id=p.class_id
                          and (f.cutoff is null or e.exam_on<f.cutoff)
                          and (
                            (f.link_kind='OWN' and exists(select 1 from student_account a
                                where a.school_id=p.school_id and a.student_id=p.student_id and a.subject=:actor
                                    and a.revoked_at is null and a.linked_at=f.linked_at))
                            or (f.link_kind='GUARDIAN' and exists(select 1 from guardian_relationship g
                                where g.school_id=p.school_id and g.student_id=p.student_id and g.subject=:actor
                                    and g.revoked_at is null and g.verified_at=f.linked_at))
                          )
                    ))
                  )
            )
            """+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("actor",actor).param("zone",proof.clock().timezone())
            .param("day",proof.clock().schoolDay()).param("limit",limit);
        if(after!=null)query.param("after",after);
        for(int i=0;i<allowed.size();i++){
            var row=allowed.get(i);var scope=row.scope();
            query.param("s"+i,scope.studentId()).param("y"+i,scope.yearId()).param("c"+i,scope.classId())
                .param("k"+i,scope.linkKind()).param("l"+i,scope.linkedAt())
                .param("d"+i,row.window().firstExcludedDay(),java.sql.Types.DATE);
        }
        var result=query.query((row,index)->new PersonalExam(row.getObject("id",UUID.class),row.getString("class_label"),
            row.getString("section"),row.getString("subject_label"),row.getString("title"),
            row.getObject("exam_on",LocalDate.class),clock(row.getInt("starts_minute")),
            clock(row.getInt("ends_minute")),row.getString("room"))).list();
        // Current authority, school date and full bounded exact-scope proof
        // must still hold after the query; a crossed onset/date, relink or
        // changed prospective scope never returns a stale page.
        if(!proof.sameBasis(personalFeedProof(actor,school)))throw feedUnavailable();
        return result;
    }

    private PersonalFeedProof personalFeedProof(String actor,UUID school){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw feedUnavailable();
        var observed=db.sql("""
            with wall as materialized(select clock_timestamp() observed_at)
            select (wall.observed_at at time zone s.timezone)::date school_day,s.timezone,wall.observed_at
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            cross join wall
            where s.id=:school and s.active and exists(
                select 1 from school_module_catalog c
                left join school_module_setting pref on pref.school_id=s.id and pref.module_key=c.module_key
                where c.module_key='exams' and coalesce(pref.enabled,c.default_enabled))
            """).param("school",school).param("actor",actor).query(PersonalFeedClock.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        // Reprove every active link, including those contributing only to a
        // past schedule row. The new future filtering must not extend the
        // time during which a revoked historical link can disclose data.
        var links=db.sql("""
            select * from (
                select a.student_id,'OWN'::text link_kind,a.linked_at from student_account a
                where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                union all
                select g.student_id,'GUARDIAN'::text,g.verified_at from guardian_relationship g
                where g.school_id=:school and g.subject=:actor and g.revoked_at is null
            ) linked order by student_id,link_kind,linked_at limit :bound
            """).param("school",school).param("actor",actor).param("bound",MAX_FEED_SCOPES+1)
            .query(PersonalFeedLink.class).list();
        if(links.size()>MAX_FEED_SCOPES)throw feedUnavailable();
        // Use only the exact placements linked to this actor that can
        // contribute to any current/future published exam. A bound protects
        // the shared school gate; never choose arbitrary leading scopes.
        var scopes=db.sql("""
            with linked as materialized (
                select a.school_id,a.student_id,'OWN'::text link_kind,a.linked_at
                from student_account a where a.school_id=:school and a.subject=:actor and a.revoked_at is null
                union all
                select g.school_id,g.student_id,'GUARDIAN'::text,g.verified_at
                from guardian_relationship g where g.school_id=:school and g.subject=:actor and g.revoked_at is null
            )
            select distinct p.student_id,p.year_id,p.class_id,l.link_kind,l.linked_at
            from linked l join student_placement p on p.school_id=l.school_id and p.student_id=l.student_id
            where exists(select 1 from exam_session e where e.school_id=p.school_id and e.year_id=p.year_id
                and e.class_id=p.class_id and e.state='PUBLISHED' and e.exam_on>=:day)
            order by p.student_id,p.year_id,p.class_id,l.link_kind,l.linked_at limit :bound
            """).param("school",school).param("actor",actor).param("day",observed.schoolDay())
            .param("bound",MAX_FEED_SCOPES+1).query(PersonalFeedScope.class).list();
        if(scopes.size()>MAX_FEED_SCOPES)throw feedUnavailable();
        var proof=new ArrayList<PersonalFeedEvidence>();
        for(var scope:scopes){
            var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
            var window=WithdrawalParticipationEvidence.scheduleWindow(db,exact,observed.observedAt().toInstant());
            if(window.observation()==WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT||
                window.observation()==WithdrawalParticipationEvidence.Observation.UNVERIFIED_RECORDED_EVIDENCE)throw feedUnavailable();
            proof.add(new PersonalFeedEvidence(scope,window));
        }
        return new PersonalFeedProof(observed,links,List.copyOf(proof));
    }
    private static ResponseStatusException feedUnavailable(){return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}

    Optional<List<AgendaExamItem>> classAgenda(String actor,ClassAgendaScope key,int lookahead) {
        schools.scope(key.school());
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        SchoolModuleService.lock(db,key.school(),"exams",true);
        if(!canReadStaff(actor,key.school()))return Optional.empty();
        var rows=db.sql("""
            select id,title,exam_on,starts_minute,ends_minute from exam_session
            where school_id=:school and year_id=:year and class_id=:class and state='PUBLISHED'
              and exam_on between :from and :to
            order by exam_on,starts_minute,id limit :limit
            """).param("school",key.school()).param("year",key.year()).param("class",key.classId())
            .param("from",key.from()).param("to",key.to()).param("limit",lookahead)
            .query((row,n)->new AgendaExamItem(row.getObject("id",UUID.class),row.getString("title"),
                row.getObject("exam_on",LocalDate.class),clock(row.getInt("starts_minute")),clock(row.getInt("ends_minute")))).list();
        return canReadStaff(actor,key.school())?Optional.of(rows):Optional.empty();
    }

    boolean canReadStaff(String actor,UUID school) {
        return schools.hasPermission(actor,school,READ)||schools.hasPermission(actor,school,MANAGE);
    }

    void access(String actor,UUID school,boolean write) {
        authorize(actor,school,write);
        SchoolModuleService.lock(db,school,"exams",true);
        authorize(actor,school,write);
        schools.scope(school);
    }

    private void authorize(String actor,UUID school,boolean write) {
        if(write) schools.require(actor,school,MANAGE);
        else if(!canReadStaff(actor,school))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void lock(UUID school,LocalDate day,String resource) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as exam_lock")
            .param("key","eduverse:exams:"+school+":"+day+":"+resource).query(Integer.class).single();
    }

    ExamSession find(UUID school,UUID id) {
        return db.sql(COLUMNS+" and e.id=:id").param("school",school).param("id",id).query(ExamCalendarService::map)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private static ExamSession map(java.sql.ResultSet r,int index) throws java.sql.SQLException {
        return new ExamSession(r.getObject("id",UUID.class),r.getObject("year_id",UUID.class),r.getObject("term_id",UUID.class),
            r.getObject("class_id",UUID.class),r.getObject("subject_id",UUID.class),r.getString("class_label"),
            r.getString("section"),r.getString("subject_label"),r.getString("title"),r.getObject("exam_on",LocalDate.class),
            clock(r.getInt("starts_minute")),clock(r.getInt("ends_minute")),r.getString("room"),r.getString("state"),r.getLong("revision"));
    }

    private static int minutes(String value) { return LocalTime.parse(value).toSecondOfDay()/60; }
    private static String clock(int minute) { return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60); }

    private void audit(String actor,UUID school,UUID id,String verb) {
        auditWithId(actor,school,id,verb,UUID.randomUUID());
    }
    void auditWithId(String actor,UUID school,UUID id,String verb,UUID audit){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:audit,:school,:actor,:verb,:id)
            """).param("audit",audit).param("school",school).param("actor",actor).param("verb",verb).param("id",id).update();
    }
}
