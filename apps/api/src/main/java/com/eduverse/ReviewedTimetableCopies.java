package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}/terms/{target}/timetable-copy")
class ReviewedTimetableCopies{
    private final ReviewedTimetableCopyService service;
    ReviewedTimetableCopies(ReviewedTimetableCopyService service){this.service=service;}
    @GetMapping
    ResponseEntity<TimetableCopyReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,@PathVariable String year,
            @PathVariable String cls,@PathVariable String target,@RequestParam MultiValueMap<String,String> query){
        if(!query.keySet().equals(Set.of("sourceTerm"))||query.get("sourceTerm").size()!=1)throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(actor(jwt),
            id(school),id(year),id(cls),id(query.getFirst("sourceTerm")),id(target)));
    }
    @PostMapping
    ResponseEntity<TimetableCopyReceipt> copy(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,@PathVariable String year,
            @PathVariable String cls,@PathVariable String target,@RequestBody TimetableCopyInput input,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
        var result=service.copy(actor(jwt),id(school),id(year),id(cls),input.sourceTermId(),id(target),input);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    private static String actor(Jwt jwt){
        String subject=SchoolDirectory.subject(jwt);
        if(subject.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return subject;
    }
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            UUID result=UUID.fromString(raw);
            if(!result.toString().equals(raw)||(result.getMostSignificantBits()==0&&result.getLeastSignificantBits()==0))throw invalid();
            return result;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
@JsonDeserialize(using=TimetableCopyInput.Decode.class)
record TimetableCopyInput(UUID sourceTermId,List<UUID> periodIds,String expectedFingerprint){
    static final int MAX_PERIODS=50;
    static class Decode extends JsonDeserializer<TimetableCopyInput>{
        @Override public TimetableCopyInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
            UUID source=null;String fingerprint=null;List<UUID> ids=null;
            var fields=new HashSet<String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
                String field=p.currentName();if(!fields.add(field))return bad(c);
                JsonToken token=p.nextToken();
                switch(field){
                    case "sourceTermId" -> {if(token!=JsonToken.VALUE_STRING)return bad(c);source=ReviewedTimetableCopies.id(p.getText());}
                    case "expectedFingerprint" -> {
                        if(token!=JsonToken.VALUE_STRING)return bad(c);fingerprint=p.getText();
                        if(!fingerprint.matches("[0-9a-f]{64}"))return bad(c);
                    }
                    case "periodIds" -> {
                        if(token!=JsonToken.START_ARRAY)return bad(c);
                        var ordered=new ArrayList<UUID>();var unique=new HashSet<UUID>();
                        while(p.nextToken()!=JsonToken.END_ARRAY){
                            if(p.currentToken()!=JsonToken.VALUE_STRING||ordered.size()>=MAX_PERIODS)return bad(c);
                            UUID id=ReviewedTimetableCopies.id(p.getText());
                            if(!unique.add(id))return bad(c);ordered.add(id);
                        }
                        if(ordered.isEmpty())return bad(c);ids=List.copyOf(ordered);
                    }
                    default -> {return bad(c);}
                }
            }
            if(source==null||fingerprint==null||ids==null||p.nextToken()!=null)return bad(c);
            return new TimetableCopyInput(source,ids,fingerprint);
        }
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(TimetableCopyInput.class,"Expected exact reviewed timetable copy");
        }
    }
}
record TimetableCopyTerm(UUID id,String label,LocalDate startsOn,LocalDate endsOn){}
record TimetableCopyReview(TimetableCopyTerm source,TimetableCopyTerm target,List<TimetablePeriod> sourcePeriods,
    String fingerprint,boolean alreadyRecorded,boolean targetContainsOtherPeriods){}
record TimetableCopyReceipt(UUID sourceTermId,UUID targetTermId,List<TimetablePeriod> recordedPeriods,boolean targetContainsOtherPeriods){}
record TimetableCopyResult(boolean created,TimetableCopyReceipt receipt){}

@Service
class ReviewedTimetableCopyService{
    private static final int MAX=TimetableCopyInput.MAX_PERIODS;
    private static final String PERMITTED="""
        with wall_clock as materialized (select clock_timestamp() observed_at),
        permitted as materialized (
            select s.id,(wall_clock.observed_at at time zone s.timezone)::date school_today
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            cross join wall_clock
            where s.id=:school and s.active and (
                select count(distinct rp.permission) from membership_role mr
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                where mr.school_id=m.school_id and mr.subject=m.subject
                  and rp.permission in ('academics.manage','academics.read')
                  and coalesce(pref.enabled,mod.default_enabled,true)
            )=2
        )
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final TimetableService timetable;
    ReviewedTimetableCopyService(JdbcClient db,SchoolService schools,TimetableService timetable){
        this.db=db;this.schools=schools;this.timetable=timetable;
    }
    private record PeriodRow(UUID id,UUID subjectId,String subjectCode,String subjectLabel,int weekday,
            int startsMinute,int endsMinute,String room,String roomKey,String teacherSubject){
        TimetablePeriod visible(){return new TimetablePeriod(id,subjectId,subjectCode,subjectLabel,weekday,clock(startsMinute),clock(endsMinute),room);}
        SchedulePeriod input(){return new SchedulePeriod(subjectId,weekday,clock(startsMinute),clock(endsMinute),room,teacherSubject);}
        PeriodRow at(UUID targetId){return new PeriodRow(targetId,subjectId,subjectCode,subjectLabel,weekday,startsMinute,endsMinute,room,roomKey,teacherSubject);}
        @Override public String toString(){return "PeriodRow[id="+id+"]";}
    }
    private record Basis(TimetableCopyTerm source,TimetableCopyTerm target,LocalDate schoolToday,boolean targetHasPeriods,boolean teachersEligible,List<PeriodRow> periods){}
    private record BasisRow(TimetableCopyTerm source,TimetableCopyTerm target,LocalDate schoolToday,boolean targetHasPeriods,boolean teacherEligible,PeriodRow period){}
    private record WeekKey(int weekday,String resource){}
    private record RecordedCopy(boolean found,boolean others,List<TimetablePeriod> periods){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    TimetableCopyReview review(String actor,UUID school,UUID year,UUID cls,UUID source,UUID target){
        start(actor,school,source,target);
        var basis=basis(actor,school,year,cls,source,target,null);
        requireBounded(basis);
        String fingerprint=fingerprint(school,year,cls,basis);
        var recorded=recorded(school,year,cls,target,basis,fingerprint);
        if(!recorded.found())requireFreshTarget(basis);
        requireManager(actor,school);
        return new TimetableCopyReview(basis.source(),basis.target(),basis.periods().stream().map(PeriodRow::visible).toList(),
            fingerprint,recorded.found(),recorded.others());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    TimetableCopyResult copy(String actor,UUID school,UUID year,UUID cls,UUID source,UUID target,TimetableCopyInput input){
        start(actor,school,source,target);
        var before=basis(actor,school,year,cls,source,target,input.periodIds());
        requireReview(school,year,cls,before,input);
        // Initial source is immutable application data. Its hidden teacher
        // bindings determine existing availability locks, never the response.
        locks(school,year,cls,before.periods());
        var checked=basis(actor,school,year,cls,source,target,input.periodIds());
        requireReview(school,year,cls,checked,input);
        if(!before.periods().equals(checked.periods()))throw conflict();
        var prior=recorded(school,year,cls,target,checked,input.expectedFingerprint());
        if(prior.found()){
            requireManager(actor,school);
            return new TimetableCopyResult(false,new TimetableCopyReceipt(source,target,prior.periods(),prior.others()));
        }
        requireFreshTarget(checked);
        // A new copy is the entire reviewed source, never an implicit
        // partial selection. Replay may bind the earlier immutable subset
        // if additional periods were later added to the source term.
        var full=basis(actor,school,year,cls,source,target,null);
        requireReview(school,year,cls,full,input);
        requireFreshTarget(full);
        if(!full.periods().equals(checked.periods()))throw conflict();

        for(PeriodRow period:full.periods()){
            requireManager(actor,school);
            try{timetable.scheduleWithId(actor,school,year,cls,target,period.input(),targetId(input.expectedFingerprint(),period.id()));}
            catch(DuplicateKeyException collision){throw conflict();}
        }
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'academic.timetable.term-copied',:target,:source)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("target",target).param("source",source).update();
        // All 7 class keys remain held across native period writes and
        // audit waits; no legacy create in either term can sneak in.
        var committed=recorded(school,year,cls,target,full,input.expectedFingerprint());
        if(!committed.found()||committed.others())throw conflict();
        // Last statement after all insert/audit waits jointly proves manager,
        // school-local date, exact source and every selected teacher's active
        // membership and recorded assignment. Membership can be deactivated
        // independently of the shared class-staff lock. Historical replay
        // returns above and does not reinterpret old teacher eligibility.
        var finalBasis=basis(actor,school,year,cls,source,target,null);
        requireReview(school,year,cls,finalBasis,input);
        if(!finalBasis.periods().equals(full.periods())||!finalBasis.target().startsOn().isAfter(finalBasis.schoolToday()))throw conflict();
        if(!finalBasis.teachersEligible())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return new TimetableCopyResult(true,new TimetableCopyReceipt(source,target,committed.periods(),false));
    }

    private void start(String actor,UUID school,UUID source,UUID target){
        schools.scope(school);
        requireManager(actor,school);
        if(source.equals(target))throw ReviewedTimetableCopies.invalid();
    }
    private void requireManager(String actor,UUID school){
        if(!db.sql(PERMITTED+" select exists(select 1 from permitted)").param("actor",actor).param("school",school)
            .query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private void locks(UUID school,UUID year,UUID cls,List<PeriodRow> rows){
        // Native schedule: substitution module -> class-staff -> class day
        // -> teacher day -> room day. All class weekdays stabilize both
        // source and target even against legacy single-period insertion.
        var teachers=new TreeSet<String>();
        for(var r:rows)if(r.teacherSubject()!=null)teachers.add(r.teacherSubject());
        if(!teachers.isEmpty())SchoolTimetableSubstitutionService.lockEnabled(db,school);
        for(String teacher:teachers)ClassStaffService.scopedLock(db,school,year,cls,teacher,true);
        for(int day=1;day<=7;day++)TimetableService.periodLock(db,school,day,"class:"+cls);
        var order=Comparator.comparingInt(WeekKey::weekday).thenComparing(WeekKey::resource);
        var teacherKeys=new TreeSet<>(order);var roomKeys=new TreeSet<>(order);
        for(var r:rows){
            if(r.teacherSubject()!=null)teacherKeys.add(new WeekKey(r.weekday(),"teacher:"+r.teacherSubject()));
            if(r.roomKey()!=null)roomKeys.add(new WeekKey(r.weekday(),"room:"+r.roomKey()));
        }
        for(var key:teacherKeys)TimetableService.periodLock(db,school,key.weekday(),key.resource());
        for(var key:roomKeys)TimetableService.periodLock(db,school,key.weekday(),key.resource());
    }

    private Basis basis(String actor,UUID school,UUID year,UUID cls,UUID source,UUID target,List<UUID> selection){
        String subset=selection==null?"":" and p.id in (:selection)";
        var statement=db.sql(PERMITTED+"""
            select a.id source_id,a.label source_label,a.starts_on source_starts,a.ends_on source_ends,
                b.id target_id,b.label target_label,b.starts_on target_starts,b.ends_on target_ends,
                allowed.school_today,exists(select 1 from class_timetable_period existing where existing.school_id=allowed.id
                    and existing.year_id=:year and existing.class_id=:class and existing.term_id=b.id) as target_has_periods,
                chosen.id period_id,chosen.subject_id,chosen.code subject_code,chosen.label subject_label,chosen.weekday,
                chosen.starts_minute,chosen.ends_minute,chosen.room,chosen.room_key,chosen.teacher_subject,
                (chosen.teacher_subject is null or exists(select 1 from class_staff staff
                  join school_membership m on m.school_id=staff.school_id and m.subject=staff.subject and m.active
                  where staff.school_id=allowed.id and staff.year_id=:year and staff.class_id=:class
                    and staff.subject=chosen.teacher_subject)) as teacher_eligible
            from permitted allowed
            join academic_class clazz on clazz.school_id=allowed.id and clazz.year_id=:year and clazz.id=:class
            join academic_term a on a.school_id=allowed.id and a.year_id=clazz.year_id and a.id=:source
            join academic_term b on b.school_id=allowed.id and b.year_id=clazz.year_id and b.id=:target
            left join lateral (
                select p.id,p.subject_id,s.code,s.label,p.weekday,p.starts_minute,p.ends_minute,p.room,p.room_key,p.teacher_subject
                from class_timetable_period p join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
                where p.school_id=allowed.id and p.year_id=:year and p.class_id=:class and p.term_id=a.id
                """+subset+"""
                order by p.weekday,p.starts_minute,p.id limit 51
            ) chosen on true order by chosen.weekday,chosen.starts_minute,chosen.id
            """).param("actor",actor).param("school",school).param("year",year).param("class",cls).param("source",source).param("target",target);
        if(selection!=null)statement.param("selection",selection);
        var rows=statement.query((rs,n)->new BasisRow(
            new TimetableCopyTerm(rs.getObject("source_id",UUID.class),rs.getString("source_label"),rs.getObject("source_starts",LocalDate.class),rs.getObject("source_ends",LocalDate.class)),
            new TimetableCopyTerm(rs.getObject("target_id",UUID.class),rs.getString("target_label"),rs.getObject("target_starts",LocalDate.class),rs.getObject("target_ends",LocalDate.class)),
            rs.getObject("school_today",LocalDate.class),rs.getBoolean("target_has_periods"),rs.getBoolean("teacher_eligible"),
            rs.getObject("period_id",UUID.class)==null?null:period(rs))).list();
        if(rows.isEmpty()){requireManager(actor,school);throw new ResponseStatusException(HttpStatus.NOT_FOUND);}
        var first=rows.getFirst();
        return new Basis(first.source(),first.target(),first.schoolToday(),first.targetHasPeriods(),rows.stream().allMatch(BasisRow::teacherEligible),rows.stream().map(BasisRow::period).filter(java.util.Objects::nonNull).toList());
    }
    private static PeriodRow period(java.sql.ResultSet rs)throws java.sql.SQLException{
        return new PeriodRow(rs.getObject("period_id",UUID.class),rs.getObject("subject_id",UUID.class),rs.getString("subject_code"),rs.getString("subject_label"),
            rs.getInt("weekday"),rs.getInt("starts_minute"),rs.getInt("ends_minute"),rs.getString("room"),rs.getString("room_key"),rs.getString("teacher_subject"));
    }
    private static void requireBounded(Basis basis){
        if(basis.periods().isEmpty())throw conflict();
        if(basis.periods().size()>MAX)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        for(var p:basis.periods()){
            if(p.room()==null?p.roomKey()!=null:p.room().isBlank()||!p.room().equals(p.room().strip())||!p.room().toLowerCase(Locale.ROOT).equals(p.roomKey()))
                throw conflict();
            if(p.teacherSubject()!=null&&(p.teacherSubject().isBlank()||p.teacherSubject().codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE)))
                throw conflict();
        }
    }
    private static void requireFreshTarget(Basis basis){
        if(basis.targetHasPeriods()||!basis.target().startsOn().isAfter(basis.schoolToday()))throw conflict();
    }
    private static void requireReview(UUID school,UUID year,UUID cls,Basis basis,TimetableCopyInput input){
        requireBounded(basis);
        if(!basis.periods().stream().map(PeriodRow::id).toList().equals(input.periodIds())||
            !fingerprint(school,year,cls,basis).equals(input.expectedFingerprint()))throw conflict();
    }
    private RecordedCopy recorded(UUID school,UUID year,UUID cls,UUID target,Basis basis,String fingerprint){
        var expected=basis.periods().stream().map(p->p.at(targetId(fingerprint,p.id()))).toList();
        var ids=expected.stream().map(PeriodRow::id).toList();
        var actual=db.sql("""
            select p.id period_id,p.subject_id,s.code subject_code,s.label subject_label,p.weekday,
              p.starts_minute,p.ends_minute,p.room,p.room_key,p.teacher_subject
            from class_timetable_period p join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:target and p.id in (:ids)
            order by p.weekday,p.starts_minute,p.id
            """).param("school",school).param("year",year).param("class",cls).param("target",target).param("ids",ids)
            .query((rs,n)->period(rs)).list();
        if(Set.copyOf(ids).size()!=ids.size())throw conflict();
        // Exact IDs are school-primary-key identities. If one is already
        // used in a different class or term, a lookup scoped to this target
        // alone must not mistake the collision for an empty new operation.
        long schoolMatches=db.sql("select count(*) from class_timetable_period where school_id=:school and id in (:ids)")
            .param("school",school).param("ids",ids).query(Long.class).single();
        if(schoolMatches!=actual.size())throw conflict();
        if(actual.isEmpty())return new RecordedCopy(false,basis.targetHasPeriods(),List.of());
        if(actual.size()!=expected.size()||!Set.copyOf(actual).equals(Set.copyOf(expected)))throw conflict();
        boolean others=db.sql("""
            select exists(select 1 from class_timetable_period p where p.school_id=:school and p.year_id=:year
                and p.class_id=:class and p.term_id=:target and p.id not in (:ids))
            """).param("school",school).param("year",year).param("class",cls).param("target",target).param("ids",ids).query(Boolean.class).single();
        return new RecordedCopy(true,others,expected.stream().map(PeriodRow::visible).toList());
    }
    private static String fingerprint(UUID school,UUID year,UUID cls,Basis basis){
        try(var bytes=new ByteArrayOutputStream();var out=new DataOutputStream(bytes)){
            out.writeUTF("eduverse-timetable-term-copy-v1");out.writeUTF(school.toString());out.writeUTF(year.toString());out.writeUTF(cls.toString());
            for(var term:List.of(basis.source(),basis.target())){
                out.writeUTF(term.id().toString());out.writeUTF(term.label());out.writeUTF(term.startsOn().toString());out.writeUTF(term.endsOn().toString());
            }
            out.writeInt(basis.periods().size());
            for(var p:basis.periods()){
                out.writeUTF(p.id().toString());out.writeUTF(p.subjectId().toString());out.writeUTF(p.subjectCode());out.writeUTF(p.subjectLabel());
                out.writeInt(p.weekday());out.writeInt(p.startsMinute());out.writeInt(p.endsMinute());
                out.writeBoolean(p.room()!=null);if(p.room()!=null)out.writeUTF(p.room());
                // V19 rows are immutable to the app. Their exact source IDs
                // bind hidden teacher assignments without revealing them in
                // a public guessable digest. Native schedule checks them.
            }
            out.flush();return HexFormat.of().formatHex(hash(bytes.toByteArray()));
        }catch(IOException failure){throw new IllegalStateException("Unable to bind timetable review",failure);}
    }
    private static UUID targetId(String fingerprint,UUID sourcePeriod){
        byte[] digest=hash(("eduverse-timetable-term-copy-id-v1:"+fingerprint+":"+sourcePeriod).getBytes(StandardCharsets.US_ASCII));
        digest[6]=(byte)((digest[6]&0x0f)|0x80);digest[8]=(byte)((digest[8]&0x3f)|0x80);
        var bytes=ByteBuffer.wrap(digest);return new UUID(bytes.getLong(),bytes.getLong());
    }
    private static byte[] hash(byte[] input){
        try{return MessageDigest.getInstance("SHA-256").digest(input);}
        catch(NoSuchAlgorithmException unavailable){throw new IllegalStateException("Missing SHA-256",unavailable);}
    }
    private static String clock(int minute){return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
