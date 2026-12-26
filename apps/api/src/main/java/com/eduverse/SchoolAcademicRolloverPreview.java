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
    private static final String MODULE="academic_rollover";
    static final int MAX_COHORT=1_000;
    private static final String POLICY="manual-next-year-v1";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolAcademicRolloverPreviewService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicRolloverCapability capabilities(String actor,UUID school){
        authorize(actor,school);
        return new AcademicRolloverCapability(true);
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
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
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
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
    private record CohortObservation(boolean allowed,
            UUID sourceYearId,String sourceYearLabel,LocalDate sourceStartsOn,LocalDate sourceEndsOn,
            UUID sourceClassId,String sourceClassLabel,String sourceSection,
            UUID targetYearId,String targetYearLabel,LocalDate targetStartsOn,LocalDate targetEndsOn,
            UUID targetClassId,String targetClassLabel,String targetSection,
            LocalDate schoolDay,Boolean targetIsNextYear,UUID studentId,AcademicRolloverReason reason){}

    private static final String CURRENT_AUTHORITY="""
        select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor and m.active
            and exists(select 1 from school_module_catalog mod
                left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                where mod.module_key='academic_rollover' and coalesce(pref.enabled,mod.default_enabled,false))
            and (select count(distinct rp.permission) from membership_role mr
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=m.school_id and mr.subject=m.subject
                  and rp.permission in ('academic_rollover.preview','academics.manage','students.read')
                  and not exists(select 1 from school_module_catalog mod
                    left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                    where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled))
            )=3) as allowed
        """;

    private AcademicRolloverSnapshot snapshot(String actor,AcademicRolloverPath path) {
        authorize(actor,path.school());
        AcademicCatalogueLock.sharedReadCommitted(db,path.school());
        requireCurrent(actor,path.school());
        // Retain relation locks from the initial bounded observation, which
        // can wait. Use only the second fresh coherent authorized statement.
        // An ordinary summary still reports one current snapshot; the exact
        // caller's expected fingerprint/day detects drift as before.
        observe(actor,path);
        var observed=observe(actor,path);
        var basis=observed.getFirst(); // LEFT JOIN sentinel even without cohort or offerings
        if(!basis.allowed())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(basis.sourceYearId()==null||basis.targetYearId()==null)throw notFound();
        var rows=observed.stream().filter(row->row.studentId()!=null)
            .map(row->new AcademicRolloverLearner(row.studentId(),row.reason())).toList();
        if(rows.size()>MAX_COHORT)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY,"Cohort exceeds supported preview size");
        var source=new AcademicRolloverClass(basis.sourceYearId(),basis.sourceYearLabel(),basis.sourceStartsOn(),
            basis.sourceEndsOn(),basis.sourceClassId(),basis.sourceClassLabel(),basis.sourceSection());
        var target=new AcademicRolloverClass(basis.targetYearId(),basis.targetYearLabel(),basis.targetStartsOn(),
            basis.targetEndsOn(),basis.targetClassId(),basis.targetClassLabel(),basis.targetSection());
        boolean isNext=basis.targetIsNextYear();
        String digest=fingerprint(path,source,target,isNext,rows);
        return new AcademicRolloverSnapshot(source,target,basis.schoolDay(),isNext,digest,rows);
    }

    private List<CohortObservation> observe(String actor,AcademicRolloverPath path){
        // Preserve the exact selected preview / AcademicNextYearPolicy tied
        // earliest start rule and original reason precedence. No learner
        // identifiers leave this private observation or change the hash format.
        return db.sql("with authority as materialized ("+CURRENT_AUTHORITY+"),"+"""
            basis as materialized (
                select sy.id source_year_id,sy.label source_year_label,sy.starts_on source_starts_on,sy.ends_on source_ends_on,
                    sc.id source_class_id,sc.label source_class_label,sc.section source_section,
                    ty.id target_year_id,ty.label target_year_label,ty.starts_on target_starts_on,ty.ends_on target_ends_on,
                    tc.id target_class_id,tc.label target_class_label,tc.section target_section,
                    coalesce(ty.starts_on=(select min(y.starts_on) from academic_year y
                        where y.school_id=s.id and y.starts_on>sy.ends_on),false) target_is_next_year,
                    (clock_timestamp() at time zone s.timezone)::date school_day
                from school s join academic_year sy on sy.school_id=s.id and sy.id=:source
                join academic_class sc on sc.school_id=s.id and sc.year_id=sy.id and sc.id=:sourceClass
                join academic_year ty on ty.school_id=s.id and ty.id=:target
                join academic_class tc on tc.school_id=s.id and tc.year_id=ty.id and tc.id=:targetClass
                cross join authority a where s.id=:school and s.active and a.allowed
            ), cohort as materialized (
                select p.student_id from student_placement p cross join basis
                where p.school_id=:school and p.year_id=:source and p.class_id=:sourceClass
                order by p.student_id limit :size
            )
            select a.allowed,basis.*,c.student_id,case
                when c.student_id is null then null
                when prior.student_id is not null then
                    case when prior.target_year_id=:target and prior.target_class_id=:targetClass
                        then 'ALREADY_PROMOTED' else 'OTHER_PROMOTION' end
                when not basis.target_is_next_year then 'TARGET_NOT_NEXT_YEAR'
                when placed.class_id=:targetClass then 'READY_EXISTING_TARGET_PLACEMENT'
                when placed.class_id is not null then 'TARGET_CLASS_CONFLICT'
                else 'READY_NEW_PLACEMENT' end reason
            from authority a left join basis on a.allowed
            left join cohort c on true
            left join student_promotion prior on prior.school_id=:school
                and prior.source_year_id=:source and prior.student_id=c.student_id
            left join student_placement placed on placed.school_id=:school
                and placed.year_id=:target and placed.student_id=c.student_id
            order by c.student_id
            """).param("actor",actor).param("school",path.school()).param("source",path.source()).param("sourceClass",path.sourceClass())
            .param("target",path.targetYear()).param("targetClass",path.targetClass()).param("size",MAX_COHORT+1)
            .query(CohortObservation.class).list();
    }
    private void authorize(String actor,UUID school){
        schools.scope(school);
        requireCurrent(actor,school);
        // Same relative lock order as the selected and reviewed learner previews.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as cohort_rollover_roles")
            .param("key","roles:"+school).query(Integer.class).single();
        SchoolModuleService.lock(db,school,MODULE,true);
        requireCurrent(actor,school);
    }
    private void requireCurrent(String actor,UUID school){
        if(!db.sql(CURRENT_AUTHORITY).param("school",school).param("actor",actor).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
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
