package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolTimetableSubstitutions {
    private static final String DATE="/academic-years/{year}/classes/{cls}/terms/{term}/timetable/{period}/substitutions/{date}",
        MINE="/my-timetable-substitutions";
    private final SchoolTimetableSubstitutionService service;
    SchoolTimetableSubstitutions(SchoolTimetableSubstitutionService service){this.service=service;}

    @GetMapping("/timetable-substitutions/capabilities")
    ResponseEntity<SubstitutionCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(MINE+"/profile")
    ResponseEntity<TimetableCoverProfile> profile(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.profile(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping(MINE+"/profile")
    ResponseEntity<TimetableCoverProfile> setProfile(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody SubstitutionInput input){
        input.exact("enabled");
        return ok(service.setProfile(SchoolDirectory.subject(jwt),school,label(jwt),input.enabled()));
    }
    @GetMapping(DATE+"/context")
    ResponseEntity<SubstitutionOccurrenceContext> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date){
        return ok(service.context(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date)));
    }
    @GetMapping(DATE+"/{substitution}")
    ResponseEntity<TimetableSubstitution> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@PathVariable UUID substitution){
        return ok(service.record(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),substitution));
    }
    @GetMapping(DATE+"/{substitution}/actions")
    ResponseEntity<SubstitutionActions> actions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@PathVariable UUID substitution){
        return ok(service.actions(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),substitution));
    }
    @GetMapping(DATE+"/candidates")
    ResponseEntity<List<SubstitutionCandidate>> candidates(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.candidates(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),limit,after));
    }
    @GetMapping(DATE)
    ResponseEntity<List<TimetableSubstitution>> records(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.records(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),limit,after));
    }
    @PostMapping(DATE)
    ResponseEntity<SubstitutionReceipt> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@RequestBody SubstitutionInput input){
        input.exact("candidateId");
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(service.draft(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),input.candidate()));
    }
    @PutMapping(DATE+"/{substitution}/state")
    ResponseEntity<SubstitutionReceipt> change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@PathVariable UUID substitution,@RequestBody SubstitutionInput input){
        input.exact("state","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,date),
            substitution,input.state(),input.revision()));
    }
    @GetMapping(MINE)
    ResponseEntity<List<OwnCoveredPeriod>> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.own(SchoolDirectory.subject(jwt),school,from,to,limit,after));
    }
    @GetMapping(MINE+"/occurrences/{year}/{cls}/{term}/{period}/{date}/{substitution}")
    ResponseEntity<OwnCoveredPeriod> ownOccurrence(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,@PathVariable UUID period,
        @PathVariable String date,@PathVariable UUID substitution,@RequestParam Map<String,String> query){
        if(!query.isEmpty()||!date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        LocalDate day;
        try{day=LocalDate.parse(date);}
        catch(DateTimeException e){return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();}
        return service.ownOccurrence(SchoolDirectory.subject(jwt),new SubstitutionPath(school,year,cls,term,period,day),substitution)
            .map(SchoolTimetableSubstitutions::ok)
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    private static String label(Jwt jwt) {
        Object name=jwt==null?null:jwt.getClaims().get("name");
        if(!(name instanceof String text))return null;
        var clean=text.strip();
        return clean.isEmpty()||clean.length()>88||clean.equals(jwt.getSubject())||clean.contains("@")||
            clean.codePoints().anyMatch(c->Character.isISOControl(c)||c=='<'||c=='>'||Character.getType(c)==Character.FORMAT||
                Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR)?null:clean;
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

record SubstitutionCapability(boolean canRead,boolean canDraft,boolean canPublish,boolean canCover,LocalDate schoolToday,String timezone) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record TimetableCoverProfile(UUID id,String label,boolean enabled) {}
record SubstitutionCandidate(UUID id,String label) {}
record SubstitutionReceipt(UUID id,String state,long revision) {}
record TimetableSubstitution(UUID id,UUID candidateId,String candidateLabel,LocalDate coverOn,String timezone,String state,long revision) {}
record OwnCoveredPeriod(UUID id,UUID yearId,UUID classId,UUID termId,UUID periodId,LocalDate coverOn,String startsAt,String endsAt,String timezone,
    String subjectLabel,String classLabel) {}
record SubstitutionPath(UUID school,UUID year,UUID cls,UUID term,UUID period,LocalDate date) {}
record BaseCoverPeriod(int weekday,int startsMinute,int endsMinute,String teacherSubject,LocalDate startsOn,LocalDate endsOn,
    String classLabel,String subjectLabel) {}
record SubstitutionOccurrenceContext(LocalDate coverOn,String startsAt,String endsAt,String timezone,String classLabel,String subjectLabel,
    boolean canDraftHere) {}
record SubstitutionActions(boolean canAssign,boolean canCancel) {}
record CandidateCoverProfile(UUID id,String teacherSubject,String label,boolean enabled) {}
record StoredTeacherSubstitution(String authorSubject,UUID profileId,String timezone,OffsetDateTime startsAt,String state,long revision) {}
record CoverWindow(OffsetDateTime start,OffsetDateTime end) {}

@JsonDeserialize(using=SubstitutionInput.Decoder.class)
record SubstitutionInput(Map<String,Object> fields) {
    void exact(String...keys){if(!fields.keySet().equals(Set.of(keys)))throw SchoolTimetableSubstitutionService.invalid();}
    boolean enabled(){
        if(!(fields.get("enabled") instanceof Boolean flag))throw SchoolTimetableSubstitutionService.invalid();
        return flag;
    }
    long revision(){
        if(!(fields.get("expectedRevision") instanceof Long n)||n<0||n>2)throw SchoolTimetableSubstitutionService.invalid();
        return n;
    }
    UUID candidate(){
        if(!(fields.get("candidateId") instanceof String id)||!id.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))
            throw SchoolTimetableSubstitutionService.invalid();
        return UUID.fromString(id);
    }
    String state(){
        if(!(fields.get("state") instanceof String state)||(!state.equals("ASSIGNED")&&!state.equals("CANCELLED")))
            throw SchoolTimetableSubstitutionService.invalid();
        return state;
    }
    static class Decoder extends JsonDeserializer<SubstitutionInput>{
        @Override public SubstitutionInput deserialize(JsonParser p,DeserializationContext ctx)throws IOException{
            if(!p.isExpectedStartObjectToken())return invalid(ctx);
            Map<String,Object> data=new HashMap<>();
            while(p.nextToken()==JsonToken.FIELD_NAME) {
                var key=p.currentName();var token=p.nextToken();
                if(data.containsKey(key)||data.size()>=2||token==null)return invalid(ctx);
                var value=switch(token){
                    case VALUE_TRUE -> Boolean.TRUE;
                    case VALUE_FALSE -> Boolean.FALSE;
                    case VALUE_STRING -> p.getTextLength()<=36?p.getText():null;
                    case VALUE_NUMBER_INT -> p.getTextLength()==1?p.getLongValue():null;
                    default -> null;
                };
                if(value==null)return invalid(ctx);
                data.put(key,value);
            }
            if(p.currentToken()!=JsonToken.END_OBJECT)return invalid(ctx);
            return new SubstitutionInput(Map.copyOf(data));
        }
        private static SubstitutionInput invalid(DeserializationContext ctx)throws IOException{
            return ctx.reportInputMismatch(SubstitutionInput.class,"Expected exact timetable substitution fields");
        }
    }
}

@Service
class SchoolTimetableSubstitutionService {
    private static final String MODULE="timetable_substitutions", READ=MODULE+".read", DRAFT=MODULE+".draft",
        PUBLISH=MODULE+".publish", COVER=MODULE+".cover";
    private static final String EXACT=" where school_id=:school and year_id=:year and class_id=:class and term_id=:term"+
        " and period_id=:period and cover_on=:day";
    private static final String CONFIRMED="""
        select exists(select 1 from school_teacher_substitution s
            join school_timetable_cover_profile v on v.school_id=s.school_id and v.id=s.profile_id
            join class_timetable_period p on p.school_id=s.school_id and p.id=s.period_id
            where s.school_id=:school and s.state='ASSIGNED' and v.teacher_subject=:teacher
                and s.cover_on between :from and :to and p.weekday=:weekday and s.ends_at>statement_timestamp()
                and p.starts_minute<:end and p.ends_minute>:start)
        """;
    private static final String ELIGIBLE="""
         from school_timetable_cover_profile v join school_membership m
            on m.school_id=v.school_id and m.subject=v.teacher_subject and m.active
         join class_staff x on x.school_id=v.school_id and x.subject=v.teacher_subject and x.year_id=:year and x.class_id=:class
         where v.school_id=:school and v.enabled and v.teacher_subject<>:original
           and exists(select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=v.school_id and mr.subject=v.teacher_subject and rp.permission='timetable_substitutions.cover')
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    SchoolTimetableSubstitutionService(JdbcClient db,SchoolService schools,ClassStaffService staff){this.db=db;this.schools=schools;this.staff=staff;}

    // The existing V19 schedule service calls this BEFORE its ClassStaff/week-day locks.
    static boolean lockEnabled(JdbcClient db,UUID school){
        SchoolModuleService.lock(db,school,MODULE,true);
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key where c.module_key=:module
            """).param("school",school).param("module",MODULE).query(Boolean.class).single();
    }
    // Called under the exact V19 teacher+weekday advisory key. A released cover
    // remains held until explicit cancellation, even if eligibility later disappears.
    static boolean clashesWithCover(JdbcClient db,UUID school,String teacher,int weekday,int start,int end,LocalDate from,LocalDate to){
        return db.sql(CONFIRMED).param("school",school).param("teacher",teacher).param("weekday",weekday).param("start",start)
            .param("end",end).param("from",from).param("to",to).query(Boolean.class).single();
    }

    @Transactional
    SubstitutionCapability capability(String actor,UUID school){
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),draft=schools.hasPermission(actor,school,DRAFT),
            publish=schools.hasPermission(actor,school,PUBLISH),cover=schools.hasPermission(actor,school,COVER);
        if(!read&&!draft&&!publish&&!cover)throw forbidden();
        var timezone=zone(school,false);
        return new SubstitutionCapability(read,draft,publish,cover,localDay(now(),timezone),timezone.getId());
    }
    @Transactional
    TimetableCoverProfile profile(String actor,UUID school){
        access(actor,school,COVER);
        return db.sql("""
            select id,label,enabled from school_timetable_cover_profile where school_id=:school and teacher_subject=:actor
            """).param("school",school).param("actor",actor).query(TimetableCoverProfile.class).optional()
            .orElseGet(()->new TimetableCoverProfile(null,null,false));
    }
    @Transactional
    TimetableCoverProfile setProfile(String actor,UUID school,String verifiedLabel,boolean enable){
        access(actor,school,COVER);
        UUID proposed=UUID.randomUUID();
        String fallback="Coverage teacher "+proposed.toString().substring(0,8);
        var row=db.sql("""
            insert into school_timetable_cover_profile(school_id,id,teacher_subject,label,enabled)
            values(:school,:id,:actor,coalesce(:label,:fallback),:enabled)
            on conflict(school_id,teacher_subject) do update
               set label=coalesce(:label,school_timetable_cover_profile.label),enabled=excluded.enabled
            returning id,label,enabled
            """).param("school",school).param("id",proposed).param("actor",actor).param("label",verifiedLabel,java.sql.Types.VARCHAR)
            .param("fallback",fallback).param("enabled",enable).query(TimetableCoverProfile.class).single();
        schools.require(actor,school,COVER);
        return row;
    }
    @Transactional
    SubstitutionOccurrenceContext context(String actor,SubstitutionPath path){
        scope(path.school());
        if(!schools.hasPermission(actor,path.school(),READ)&&!schools.hasPermission(actor,path.school(),DRAFT))throw forbidden();
        var zone=zone(path.school(),true);
        var exactPeriod=period(path);
        boolean canDraft=schools.hasPermission(actor,path.school(),DRAFT);
        if(!canDraft&&!schools.hasPermission(actor,path.school(),READ))throw forbidden();
        boolean available=canDraft&&acceptsNow(path,exactPeriod,zone)&&!closed(path)
            &&!exact(db.sql("select exists(select 1 from school_teacher_substitution"+EXACT+" and state<>'CANCELLED')"),path)
                .query(Boolean.class).single();
        if(!schools.hasPermission(actor,path.school(),READ)&&!schools.hasPermission(actor,path.school(),DRAFT))throw forbidden();
        return new SubstitutionOccurrenceContext(path.date(),wall(exactPeriod.startsMinute()),wall(exactPeriod.endsMinute()),zone.getId(),
            exactPeriod.classLabel(),exactPeriod.subjectLabel(),available&&schools.hasPermission(actor,path.school(),DRAFT));
    }
    @Transactional
    TimetableSubstitution record(String actor,SubstitutionPath path,UUID id) {
        access(actor,path.school(),READ);
        period(path);
        var row=exact(db.sql("select id,profile_id candidate_id,cover_label candidate_label,cover_on,timezone,state,revision"+
            " from school_teacher_substitution"+EXACT+" and id=:id for share"),path).param("id",id)
            .query(TimetableSubstitution.class).optional().orElseThrow(SchoolTimetableSubstitutionService::notFound);
        schools.require(actor,path.school(),READ);
        return row;
    }
    @Transactional
    SubstitutionActions actions(String actor,SubstitutionPath path,UUID id) {
        access(actor,path.school(),READ);
        boolean canPublish=schools.hasPermission(actor,path.school(),PUBLISH);
        if(!canPublish&&!schools.hasPermission(actor,path.school(),DRAFT))throw forbidden();
        var zone=zone(path.school(),true);
        var exactPeriod=period(path);
        var initial=stored(path,id,false);
        CandidateCoverProfile candidate=null;
        // Before a possible assign, take the same locks in the same order as
        // the writer. Preview never changes rows or confers write authority.
        if(canPublish&&initial.state().equals("DRAFT")&&!initial.authorSubject().equals(actor)&&!closed(path)){
            var proposed=profile(path.school(),initial.profileId(),false);
            ClassStaffService.scopedLock(db,path.school(),path.year(),path.cls(),proposed.teacherSubject(),true);
            TimetableService.periodLock(db,path.school(),exactPeriod.weekday(),"teacher:"+proposed.teacherSubject());
            candidate=profile(path.school(),initial.profileId(),true);
        }
        var row=stored(path,id," for share");
        schools.require(actor,path.school(),READ);
        canPublish=schools.hasPermission(actor,path.school(),PUBLISH);
        boolean canDraft=schools.hasPermission(actor,path.school(),DRAFT);
        if(!canPublish&&!canDraft)throw forbidden();
        boolean draft=row.state().equals("DRAFT"),assigned=row.state().equals("ASSIGNED");
        boolean assign=canPublish&&candidate!=null&&draft&&!row.authorSubject().equals(actor)&&row.timezone().equals(zone.getId())&&
            eligible(path,exactPeriod,candidate)&&acceptsNow(path,exactPeriod,zone)&&!clashesWithBase(path,exactPeriod,candidate.teacherSubject())&&
            !clashesWithCover(db,path.school(),candidate.teacherSubject(),exactPeriod.weekday(),exactPeriod.startsMinute(),exactPeriod.endsMinute(),
                path.date(),path.date());
        boolean cancel=((draft&&canDraft)||(assigned&&canPublish))&&row.startsAt().isAfter(now());
        return new SubstitutionActions(assign,cancel);
    }
    @Transactional
    List<SubstitutionCandidate> candidates(String actor,SubstitutionPath path,int limit,UUID after){
        access(actor,path.school(),DRAFT);
        var zone=zone(path.school(),false);
        var period=period(path);
        actionable(path,period,zone);
        schoolOpen(path);
        schools.require(actor,path.school(),DRAFT);
        var q=db.sql("select v.id,v.label"+ELIGIBLE+(after==null?"":" and v.id>:after")+" order by v.id limit :limit")
            .param("school",path.school()).param("year",path.year()).param("class",path.cls()).param("original",period.teacherSubject()).param("limit",limit);
        if(after!=null)q.param("after",after);
        return q.query(SubstitutionCandidate.class).list();
    }
    @Transactional
    List<TimetableSubstitution> records(String actor,SubstitutionPath path,int limit,UUID after){
        access(actor,path.school(),READ);
        period(path);
        var q=exact(db.sql("select id,profile_id candidate_id,cover_label candidate_label,cover_on,timezone,state,revision"+
            " from school_teacher_substitution"+EXACT+(after==null?"":" and id>:after")+" order by id limit :limit"),path).param("limit",limit);
        if(after!=null)q.param("after",after);
        return q.query(TimetableSubstitution.class).list();
    }
    @Transactional
    SubstitutionReceipt draft(String actor,SubstitutionPath path,UUID candidate){
        access(actor,path.school(),DRAFT);
        var zone=zone(path.school(),true);
        var period=period(path);
        schoolOpen(path);
        var profile=profile(path.school(),candidate,false);
        ClassStaffService.scopedLock(db,path.school(),path.year(),path.cls(),profile.teacherSubject(),true);
        var verified=profile(path.school(),candidate,true);
        schools.require(actor,path.school(),DRAFT);
        requireEligible(path,period,verified);
        var times=actionable(path,period,zone);
        var result=exact(db.sql("""
            insert into school_teacher_substitution(school_id,year_id,class_id,term_id,period_id,id,cover_on,timezone,
               starts_at,ends_at,profile_id,cover_label,author_subject)
            values(:school,:year,:class,:term,:period,:id,:day,:zone,:start,:end,:profile,:label,:actor)
            on conflict do nothing returning id,state,revision
            """),path).param("id",UUID.randomUUID()).param("zone",zone.getId()).param("start",times.start()).param("end",times.end())
            .param("profile",candidate).param("label",verified.label()).param("actor",actor).query(SubstitutionReceipt.class)
            .optional().orElseThrow(SchoolTimetableSubstitutionService::conflict);
        schools.require(actor,path.school(),DRAFT);
        requireEligible(path,period,verified);
        audit(actor,path.school(),result.id(),"timetable.substitution.drafted");
        return result;
    }
    @Transactional
    SubstitutionReceipt change(String actor,SubstitutionPath path,UUID id,String target,long expected){
        scope(path.school());
        boolean assigning=target.equals("ASSIGNED");
        if(assigning)schools.require(actor,path.school(),PUBLISH);
        else if(!schools.hasPermission(actor,path.school(),DRAFT)&&!schools.hasPermission(actor,path.school(),PUBLISH))throw forbidden();
        var basis=period(path);
        var pre=stored(path,id,false);
        if(assigning){
            var zone=zone(path.school(),true);
            schoolOpen(path);
            var profile=profile(path.school(),pre.profileId(),false);
            ClassStaffService.scopedLock(db,path.school(),path.year(),path.cls(),profile.teacherSubject(),true);
            TimetableService.periodLock(db,path.school(),basis.weekday(),"teacher:"+profile.teacherSubject());
            var eligible=profile(path.school(),pre.profileId(),true);
            var old=stored(path,id,true);
            schools.require(actor,path.school(),PUBLISH);
            if(old.revision()!=expected||!old.state().equals("DRAFT")||actor.equals(old.authorSubject())||!old.timezone().equals(zone.getId()))
                throw conflict();
            requireEligible(path,basis,eligible);
            actionable(path,basis,zone);
            if(clashesWithBase(path,basis,eligible.teacherSubject())||clashesWithCover(db,path.school(),eligible.teacherSubject(),basis.weekday(),
                basis.startsMinute(),basis.endsMinute(),path.date(),path.date()))throw conflict();
        }else{
            // Cancellation only releases availability and never needs a V19 lock.
            var old=stored(path,id,true);
            schools.require(actor,path.school(),old.state().equals("DRAFT")?DRAFT:PUBLISH);
            if(old.revision()!=expected||old.state().equals("CANCELLED")||!old.startsAt().isAfter(now()))throw conflict();
        }
        var q=exact(db.sql("update school_teacher_substitution set state=:target,revision=revision+1"+
            (assigning?",publisher_subject=:actor":"")+EXACT+" and id=:id returning id,state,revision"),path)
            .param("id",id).param("target",target);
        if(assigning)q.param("actor",actor);
        var saved=q.query(SubstitutionReceipt.class).single();
        audit(actor,path.school(),saved.id(),assigning?"timetable.substitution.assigned":"timetable.substitution.cancelled");
        return saved;
    }

    @Transactional
    List<OwnCoveredPeriod> own(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after){
        access(actor,school,COVER);
        SchoolModuleService.lock(db,school,"calendar",true);
        var today=localDay(now(),zone(school,false));
        if(from.isBefore(today.minusDays(30))||to.isAfter(today.plusDays(30))||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>=31)
            throw invalid();
        var q=db.sql("""
             select s.id,s.year_id,s.class_id,s.term_id,s.period_id,s.cover_on,
                lpad((p.starts_minute/60)::text,2,'0')||':'||lpad((p.starts_minute%60)::text,2,'0') starts_at,
                lpad((p.ends_minute/60)::text,2,'0')||':'||lpad((p.ends_minute%60)::text,2,'0') ends_at,
                s.timezone,a.label subject_label,c.label class_label
             from school_teacher_substitution s
             join school_timetable_cover_profile v on v.school_id=s.school_id and v.id=s.profile_id and v.enabled
             join class_timetable_period p on p.school_id=s.school_id and p.id=s.period_id
             join academic_subject a on a.school_id=p.school_id and a.year_id=p.year_id and a.id=p.subject_id
             join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
             where s.school_id=:school and v.teacher_subject=:actor and s.state='ASSIGNED'
               and s.cover_on between :from and :to
               and exists(select 1 from class_staff x where x.school_id=s.school_id and x.year_id=s.year_id and x.class_id=s.class_id
                    and x.subject=v.teacher_subject)
               and not exists(select 1 from school_calendar_event e
                    join school_module_catalog mod on mod.module_key='calendar'
                    left join school_module_setting setting on setting.school_id=s.school_id and setting.module_key=mod.module_key
                    where e.school_id=s.school_id and e.year_id=s.year_id and (e.class_id is null or e.class_id=s.class_id)
                      and e.state='PUBLISHED' and e.event_kind='CLOSURE' and s.cover_on between e.starts_on and e.ends_on
                      and coalesce(setting.enabled,mod.default_enabled))
            """+(after==null?"":" and s.id>:after")+" order by s.id limit :limit for share of s")
            .param("school",school).param("actor",actor).param("from",from).param("to",to).param("limit",limit);
        if(after!=null)q.param("after",after);
        var rows=q.query(OwnCoveredPeriod.class).list();
        schools.require(actor,school,COVER);
        // Class/profile may have changed while a selected row's state lock waited.
        if(!rows.isEmpty()&&!profile(actor,school).enabled())return List.of();
        return rows.stream().filter(row->staff.assigned(actor,school,row.yearId(),row.classId(),false)).toList();
    }
    @Transactional
    Optional<OwnCoveredPeriod> ownOccurrence(String actor,SubstitutionPath path,UUID id){
        var school=path.school();
        access(actor,school,COVER);
        var timezone=zone(school,true);
        if(!ownCoverDay(path.date(),timezone)||!staff.assigned(actor,school,path.year(),path.cls(),false)||closed(path))
            return Optional.empty();
        // Lock in the same order as appointment: calendar, class assignment, cover profile, then occurrence.
        ClassStaffService.scopedLock(db,school,path.year(),path.cls(),actor,true);
        schools.require(actor,school,COVER);
        if(!staff.assigned(actor,school,path.year(),path.cls(),false))return Optional.empty();
        var ownProfile=db.sql("""
            select id from school_timetable_cover_profile
            where school_id=:school and teacher_subject=:actor and enabled for share
            """).param("school",school).param("actor",actor).query(UUID.class).optional();
        if(ownProfile.isEmpty())return Optional.empty();
        var row=db.sql("""
            select s.id,s.year_id,s.class_id,s.term_id,s.period_id,s.cover_on,
                to_char(s.starts_at at time zone s.timezone,'HH24:MI') starts_at,
                to_char(s.ends_at at time zone s.timezone,'HH24:MI') ends_at,
                s.timezone,a.label subject_label,c.label class_label
            from school_teacher_substitution s
            join class_timetable_period p on p.school_id=s.school_id and p.year_id=s.year_id
                and p.class_id=s.class_id and p.term_id=s.term_id and p.id=s.period_id
            join academic_subject a on a.school_id=p.school_id and a.year_id=p.year_id and a.id=p.subject_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where s.school_id=:school and s.year_id=:year and s.class_id=:class and s.term_id=:term
                and s.period_id=:period and s.cover_on=:day and s.id=:id and s.profile_id=:profile and s.state='ASSIGNED'
            for share of s
            """).param("school",school).param("year",path.year()).param("class",path.cls()).param("term",path.term())
              .param("period",path.period()).param("day",path.date()).param("id",id).param("profile",ownProfile.get())
              .query(OwnCoveredPeriod.class).optional();
        // Permission revocation has no occurrence-row lock; re-read it after any wait, before disclosure.
        schools.require(actor,school,COVER);
        return ownCoverDay(path.date(),timezone)&&staff.assigned(actor,school,path.year(),path.cls(),false)?row:Optional.empty();
    }
    private boolean ownCoverDay(LocalDate day,ZoneId timezone){
        long offset=ChronoUnit.DAYS.between(localDay(now(),timezone),day);
        return offset>=-30&&offset<=30;
    }
    private boolean clashesWithBase(SubstitutionPath path,BaseCoverPeriod period,String teacher){
        return db.sql("""
            select exists(select 1 from class_timetable_period p join academic_term t
                on t.school_id=p.school_id and t.year_id=p.year_id and t.id=p.term_id
                where p.school_id=:school and p.teacher_subject=:teacher and p.weekday=:weekday
                  and :day between t.starts_on and t.ends_on and p.starts_minute<:end and p.ends_minute>:start)
            """).param("school",path.school()).param("teacher",teacher).param("weekday",period.weekday())
            .param("day",path.date()).param("start",period.startsMinute()).param("end",period.endsMinute()).query(Boolean.class).single();
    }
    private boolean eligible(SubstitutionPath path,BaseCoverPeriod period,CandidateCoverProfile candidate) {
        return candidate.enabled()&&!candidate.teacherSubject().equals(period.teacherSubject())
          &&staff.assigned(candidate.teacherSubject(),path.school(),path.year(),path.cls(),false)
          &&schools.hasPermission(candidate.teacherSubject(),path.school(),COVER);
    }
    private void requireEligible(SubstitutionPath path,BaseCoverPeriod period,CandidateCoverProfile candidate) {
        if(!eligible(path,period,candidate))throw notFound();
    }
    private CandidateCoverProfile profile(UUID school,UUID id,boolean lock){
        return db.sql("select id,teacher_subject,label,enabled from school_timetable_cover_profile where school_id=:school and id=:id"+
            (lock?" for share":"")).param("school",school).param("id",id).query(CandidateCoverProfile.class).optional()
            .orElseThrow(SchoolTimetableSubstitutionService::notFound);
    }
    private BaseCoverPeriod period(SubstitutionPath path){
        var row=db.sql("""
            select p.weekday,p.starts_minute,p.ends_minute,p.teacher_subject,t.starts_on,t.ends_on,c.label class_label,a.label subject_label
            from class_timetable_period p join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=p.term_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            join academic_subject a on a.school_id=p.school_id and a.year_id=p.year_id and a.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term and p.id=:period
            """).param("school",path.school()).param("year",path.year()).param("class",path.cls()).param("term",path.term())
            .param("period",path.period()).query(BaseCoverPeriod.class).optional().orElseThrow(SchoolTimetableSubstitutionService::notFound);
        if(row.teacherSubject()==null||path.date().getDayOfWeek().getValue()!=row.weekday()
            ||path.date().isBefore(row.startsOn())||path.date().isAfter(row.endsOn()))throw notFound();
        return row;
    }
    private boolean closed(SubstitutionPath path){
        return SchoolCalendarService.closed(db,path.school(),path.year(),path.cls(),path.date());
    }
    private void schoolOpen(SubstitutionPath path){if(closed(path))throw conflict();}
    private boolean acceptsNow(SubstitutionPath path,BaseCoverPeriod period,ZoneId zone) {
        try{actionable(path,period,zone);return true;}
        catch(ResponseStatusException e){
            if(e.getStatusCode()==HttpStatus.CONFLICT||e.getStatusCode()==HttpStatus.BAD_REQUEST)return false;
            throw e;
        }
    }
    private static String wall(int minute){return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60);}
    private CoverWindow actionable(SubstitutionPath path,BaseCoverPeriod period,ZoneId zone){
        var observed=now();var today=localDay(observed,zone);
        if(path.date().isBefore(today)||path.date().isAfter(today.plusDays(30)))throw invalid();
        var schedule=window(path.date(),period.startsMinute(),period.endsMinute(),zone);
        if(!schedule.start().isAfter(observed))throw conflict();
        return schedule;
    }
    static CoverWindow window(LocalDate day,int start,int end,ZoneId zone){
        var begin=day.atTime(LocalTime.ofSecondOfDay(start*60L));var finish=day.atTime(LocalTime.ofSecondOfDay(end*60L));
        var a=zone.getRules().getValidOffsets(begin);var b=zone.getRules().getValidOffsets(finish);
        if(a.size()!=1||b.size()!=1)throw invalid();
        var window=new CoverWindow(begin.atOffset(a.getFirst()),finish.atOffset(b.getFirst()));
        if(!window.end().isAfter(window.start()))throw invalid();
        return window;
    }
    private StoredTeacherSubstitution stored(SubstitutionPath path,UUID id,boolean lock){
        return stored(path,id,lock?" for update":"");
    }
    private StoredTeacherSubstitution stored(SubstitutionPath path,UUID id,String lock){
        return exact(db.sql("select author_subject,profile_id,timezone,starts_at,state,revision from school_teacher_substitution"+
            EXACT+" and id=:id"+lock),path).param("id",id).query(StoredTeacherSubstitution.class).optional()
            .orElseThrow(SchoolTimetableSubstitutionService::notFound);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,SubstitutionPath path){
        return q.param("school",path.school()).param("year",path.year()).param("class",path.cls()).param("term",path.term())
            .param("period",path.period()).param("day",path.date());
    }
    private void scope(UUID school){schools.scope(school);if(!lockEnabled(db,school))throw forbidden();}
    private void access(String actor,UUID school,String grant){scope(school);schools.require(actor,school,grant);}
    private ZoneId zone(UUID school,boolean lock){
        return ZoneId.of(db.sql("select timezone from school where id=:school and active"+(lock?" for share":""))
            .param("school",school).query(String.class).optional().orElseThrow(SchoolTimetableSubstitutionService::forbidden));
    }
    private OffsetDateTime now(){return db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();}
    private static LocalDate localDay(OffsetDateTime time,ZoneId zone){return time.atZoneSameInstant(zone).toLocalDate();}
    private void audit(String actor,UUID school,UUID id,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("resource",id).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
