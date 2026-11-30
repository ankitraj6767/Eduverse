package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.util.EnumMap;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolAcademicRolloverPreview {
    private static final String EXACT="/academic-years/{source}/classes/{sourceClass}/rollover-preview";
    private final SchoolAcademicRolloverPreviewService service;
    SchoolAcademicRolloverPreview(SchoolAcademicRolloverPreviewService service){this.service=service;}

    @GetMapping("/academic-rollover/capabilities")
    ResponseEntity<AcademicRolloverCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return privateBody(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(EXACT)
    ResponseEntity<AcademicRolloverPreview> summary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID source,
        @PathVariable UUID sourceClass,@RequestParam UUID targetYearId,@RequestParam UUID targetClassId){
        return privateBody(service.summary(SchoolDirectory.subject(jwt),new AcademicRolloverPath(school,source,sourceClass,targetYearId,targetClassId)));
    }
    @GetMapping(EXACT+"/students/{student}")
    ResponseEntity<AcademicRolloverExactReason> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID source,
        @PathVariable UUID sourceClass,@PathVariable UUID student,@RequestParam UUID targetYearId,@RequestParam UUID targetClassId,
        @RequestParam(required=false) String expectedSnapshot,HttpServletRequest request){
        return privateBody(service.exact(SchoolDirectory.subject(jwt),
            new AcademicRolloverPath(school,source,sourceClass,targetYearId,targetClassId),student,expectedSnapshot,
            request.getParameterValues("expectedSchoolDay"),request.getParameterValues("expectedSnapshot")));
    }
    private static <T> ResponseEntity<T> privateBody(T data){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(data);}
}

enum AcademicRolloverReason {
    READY_NEW_PLACEMENT,READY_EXISTING_TARGET_PLACEMENT,ALREADY_PROMOTED,OTHER_PROMOTION,TARGET_CLASS_CONFLICT,TARGET_NOT_NEXT_YEAR;
    boolean canUseManualPromotion() {
        return this==READY_NEW_PLACEMENT||this==READY_EXISTING_TARGET_PLACEMENT||this==ALREADY_PROMOTED;
    }
}
record AcademicRolloverCapability(boolean enabled) {}
record AcademicRolloverPath(UUID school,UUID source,UUID sourceClass,UUID targetYear,UUID targetClass) {}
record AcademicRolloverClass(UUID yearId,String yearLabel,LocalDate startsOn,LocalDate endsOn,UUID classId,String classLabel,String section) {}
record AcademicRolloverCounts(int total,int readyNewPlacement,int readyExistingTargetPlacement,int alreadyPromoted,int otherPromotion,
    int targetClassConflict,int targetNotNextYear) {}
record AcademicRolloverPreview(AcademicRolloverClass source,AcademicRolloverClass target,LocalDate schoolToday,String policy,
    boolean targetIsNextYear,String snapshot,AcademicRolloverCounts counts) {}
record AcademicRolloverExactReason(AcademicRolloverReason reason,boolean canUseManualPromotion,String snapshot) {}
record AcademicRolloverLearner(UUID studentId,AcademicRolloverReason reason) {}
record AcademicRolloverSnapshot(AcademicRolloverClass source,AcademicRolloverClass target,LocalDate day,boolean next,
    String fingerprint,List<AcademicRolloverLearner> learners) {}

@Service
class SchoolAcademicRolloverPreviewService {
    private static final String MODULE="academic_rollover", PREVIEW=MODULE+".preview";
    static final int MAX_COHORT=1_000;
    private static final String POLICY="manual-next-year-v1";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolAcademicRolloverPreviewService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    AcademicRolloverCapability capabilities(String actor,UUID school){
        authorize(actor,school);
        return new AcademicRolloverCapability(true);
    }
    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    AcademicRolloverPreview summary(String actor,AcademicRolloverPath path){
        var reviewed=snapshot(actor,path);
        var totals=new EnumMap<AcademicRolloverReason,Integer>(AcademicRolloverReason.class);
        for(var item:reviewed.learners())totals.merge(item.reason(),1,Integer::sum);
        var counts=new AcademicRolloverCounts(reviewed.learners().size(),
            count(totals,AcademicRolloverReason.READY_NEW_PLACEMENT),count(totals,AcademicRolloverReason.READY_EXISTING_TARGET_PLACEMENT),
            count(totals,AcademicRolloverReason.ALREADY_PROMOTED),count(totals,AcademicRolloverReason.OTHER_PROMOTION),
            count(totals,AcademicRolloverReason.TARGET_CLASS_CONFLICT),count(totals,AcademicRolloverReason.TARGET_NOT_NEXT_YEAR));
        return new AcademicRolloverPreview(reviewed.source(),reviewed.target(),reviewed.day(),POLICY,reviewed.next(),reviewed.fingerprint(),counts);
    }
    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    AcademicRolloverExactReason exact(String actor,AcademicRolloverPath path,UUID student,String expected,String[] schoolDays,String[] snapshots){
        var reviewed=snapshot(actor,path);
        var status=reviewed.learners().stream().filter(row->row.studentId().equals(student)).findFirst()
            .orElseThrow(SchoolAcademicRolloverPreviewService::notFound).reason();
        var day=AcademicRolloverReviewDay.check(schoolDays,snapshots,reviewed.day());
        if(day==AcademicRolloverReviewDay.Result.INVALID)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(day==AcademicRolloverReviewDay.Result.STALE)
            throw new ResponseStatusException(HttpStatus.CONFLICT,"Preview changed; refresh before review");
        if(expected!=null){
            if(!expected.matches("[0-9a-f]{64}"))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            if(!expected.equals(reviewed.fingerprint()))throw new ResponseStatusException(HttpStatus.CONFLICT,"Preview changed; refresh before review");
        }
        return new AcademicRolloverExactReason(status,status.canUseManualPromotion(),reviewed.fingerprint());
    }
    private AcademicRolloverSnapshot snapshot(String actor,AcademicRolloverPath path) {
        authorize(actor,path.school());
        var source=offering(path.school(),path.source(),path.sourceClass());
        var target=offering(path.school(),path.targetYear(),path.targetClass());
        // Mirrors V24: every year tied at the earliest start strictly after
        // source end is eligible. Check existing manual replay first per learner.
        boolean isNext=db.sql("""
            select coalesce(:target_start=min(starts_on),false) from academic_year where school_id=:school and starts_on>:source_end
            """).param("school",path.school()).param("source_end",source.endsOn()).param("target_start",target.startsOn())
            .query(Boolean.class).single();
        var rows=db.sql("""
            with cohort as materialized (
                select p.student_id from student_placement p
                where p.school_id=:school and p.year_id=:source and p.class_id=:sourceClass
                order by p.student_id limit :size
            )
            select c.student_id,case
                when prior.student_id is not null then
                    case when prior.target_year_id=:target and prior.target_class_id=:targetClass
                         then 'ALREADY_PROMOTED' else 'OTHER_PROMOTION' end
                when not :isNext then 'TARGET_NOT_NEXT_YEAR'
                when placed.class_id=:targetClass then 'READY_EXISTING_TARGET_PLACEMENT'
                when placed.class_id is not null then 'TARGET_CLASS_CONFLICT'
                else 'READY_NEW_PLACEMENT' end reason
            from cohort c left join student_promotion prior
                on prior.school_id=:school and prior.source_year_id=:source and prior.student_id=c.student_id
            left join student_placement placed on placed.school_id=:school and placed.year_id=:target and placed.student_id=c.student_id
            order by c.student_id
            """).param("school",path.school()).param("source",path.source()).param("sourceClass",path.sourceClass())
            .param("target",path.targetYear()).param("targetClass",path.targetClass()).param("isNext",isNext).param("size",MAX_COHORT+1)
            .query(AcademicRolloverLearner.class).list();
        if(rows.size()>MAX_COHORT)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY,"Cohort exceeds supported preview size");
        var date=db.sql("""
            select (clock_timestamp() at time zone timezone)::date from school where id=:school and active
            """).param("school",path.school()).query(LocalDate.class).optional().orElseThrow(SchoolAcademicRolloverPreviewService::notFound);
        String digest=fingerprint(path,source,target,isNext,rows);
        return new AcademicRolloverSnapshot(source,target,date,isNext,digest,rows);
    }
    private void authorize(String actor,UUID school){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,PREVIEW);
        schools.require(actor,school,"academics.manage");
        schools.require(actor,school,"students.read");
    }
    private AcademicRolloverClass offering(UUID school,UUID year,UUID clazz){
        return db.sql("""
            select y.id year_id,y.label year_label,y.starts_on,y.ends_on,c.id class_id,c.label class_label,c.section
            from academic_class c join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            where c.school_id=:school and c.year_id=:year and c.id=:class
            """).param("school",school).param("year",year).param("class",clazz).query(AcademicRolloverClass.class).optional()
            .orElseThrow(SchoolAcademicRolloverPreviewService::notFound);
    }
    private static int count(EnumMap<AcademicRolloverReason,Integer> counts,AcademicRolloverReason kind){return counts.getOrDefault(kind,0);}
    private static String fingerprint(AcademicRolloverPath path,AcademicRolloverClass source,AcademicRolloverClass target,
        boolean next,List<AcademicRolloverLearner> rows) {
        try {
            var digest=MessageDigest.getInstance("SHA-256");
            part(digest,POLICY);part(digest,path.school().toString());part(digest,path.source().toString());
            part(digest,path.sourceClass().toString());part(digest,path.targetYear().toString());part(digest,path.targetClass().toString());
            part(digest,source.startsOn().toString());part(digest,source.endsOn().toString());part(digest,source.yearLabel());
            part(digest,source.classLabel());part(digest,source.section());
            part(digest,target.startsOn().toString());part(digest,target.endsOn().toString());part(digest,target.yearLabel());
            part(digest,target.classLabel());part(digest,target.section());part(digest,Boolean.toString(next));
            for(var row:rows){part(digest,row.studentId().toString());part(digest,row.reason().name());}
            return HexFormat.of().formatHex(digest.digest());
        } catch(NoSuchAlgorithmException impossible){throw new IllegalStateException("SHA-256 unavailable",impossible);}
    }
    private static void part(MessageDigest digest,String component){
        byte[] bytes=component.getBytes(StandardCharsets.UTF_8);
        digest.update((byte)(bytes.length>>>24));digest.update((byte)(bytes.length>>>16));
        digest.update((byte)(bytes.length>>>8));digest.update((byte)bytes.length);
        digest.update(bytes);
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
