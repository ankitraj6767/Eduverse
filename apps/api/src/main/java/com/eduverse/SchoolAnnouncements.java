package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolAnnouncements {
    private final SchoolAnnouncementService notices;
    SchoolAnnouncements(SchoolAnnouncementService notices) { this.notices=notices; }
    @GetMapping("/announcements/capabilities")
    ResponseEntity<AnnouncementStaffCapabilities> staffCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,notices.staffCapabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/announcements")
    ResponseEntity<List<StaffAnnouncement>> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) UUID year,@RequestParam(required=false) UUID schoolClass,
        @RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,notices.staff(SchoolDirectory.subject(jwt),school,year,schoolClass,limit,after));
    }
    @GetMapping("/announcements/{notice}")
    ResponseEntity<StaffAnnouncement> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID notice,
        @RequestParam(required=false) UUID year,@RequestParam(required=false) UUID schoolClass) {
        return result(HttpStatus.OK,notices.exact(SchoolDirectory.subject(jwt),school,year,schoolClass,notice));
    }
    @PostMapping("/announcements")
    ResponseEntity<StaffAnnouncement> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewAnnouncement input) {
        return result(HttpStatus.CREATED,notices.create(SchoolDirectory.subject(jwt),school,input));
    }
    @PutMapping("/announcements/{notice}/draft")
    ResponseEntity<StaffAnnouncement> edit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID notice,
        @RequestParam(required=false) UUID year,@RequestParam(required=false) UUID schoolClass,@Valid @RequestBody EditAnnouncement input) {
        return result(HttpStatus.OK,notices.edit(SchoolDirectory.subject(jwt),school,year,schoolClass,notice,input));
    }
    @PutMapping("/announcements/{notice}/publication")
    ResponseEntity<StaffAnnouncement> publication(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID notice,
        @RequestParam(required=false) UUID year,@RequestParam(required=false) UUID schoolClass,@Valid @RequestBody AnnouncementPublication input) {
        return result(HttpStatus.OK,notices.transition(SchoolDirectory.subject(jwt),school,year,schoolClass,notice,input));
    }
    @GetMapping("/my-announcements/capabilities")
    ResponseEntity<MemberAnnouncementCapabilities> memberCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return result(HttpStatus.OK,notices.memberCapabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping({"/my-announcements","/my-announcements/children/{child}"})
    ResponseEntity<List<MemberAnnouncement>> member(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,notices.member(SchoolDirectory.subject(jwt),school,child,limit,after));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T value) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(value);
    }
}
record AnnouncementStaffCapabilities(boolean canRead,boolean canManage,boolean schoolWideManage) {}
record MemberAnnouncementCapabilities(boolean enabled) {}
record StaffAnnouncement(UUID id,UUID yearId,UUID classId,String title,String body,String state,long revision,OffsetDateTime publishedAt) {}
record MemberAnnouncement(UUID cursor,String title,String body,String audience,OffsetDateTime publishedAt) {}
record NewAnnouncement(UUID yearId,UUID classId,@NotBlank @Size(max=160) String title,@NotBlank @Size(max=8000) String body) {}
record EditAnnouncement(@NotBlank @Size(max=160) String title,@NotBlank @Size(max=8000) String body,
                          @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
enum AnnouncementState { PUBLISHED, WITHDRAWN }
record AnnouncementPublication(@NotNull AnnouncementState state,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolAnnouncementService {
    private static final String MANAGE="announcements.manage", READ="announcements.read";
    private static final String STAFF="select id,year_id,class_id,title,body,state,revision,published_at from school_announcement where school_id=:school";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService classStaff;
    @Value("${eduverse.withdrawal.class-announcement-feed-guard-enabled:false}")
    private boolean withdrawalClassAnnouncementFeedGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    private static final int MAX_NOTICE_SCOPES=128;
    SchoolAnnouncementService(JdbcClient db,SchoolService schools,ClassStaffService classStaff) {
        this.db=db; this.schools=schools; this.classStaff=classStaff;
    }
    @Transactional
    AnnouncementStaffCapabilities staffCapabilities(String actor,UUID school) {
        scope(school);
        boolean manage=schools.hasPermission(actor,school,MANAGE);
        if(!manage&&!schools.hasPermission(actor,school,READ)) throw forbidden();
        return new AnnouncementStaffCapabilities(true,manage,manage&&schools.hasPermission(actor,school,"schools.modules.manage"));
    }
    @Transactional
    List<StaffAnnouncement> staff(String actor,UUID school,UUID year,UUID cls,int limit,UUID after) {
        boolean manage=access(actor,school,year,cls,false);
        var q=audience(STAFF+(manage?"":" and state='PUBLISHED'")+(after==null?"":" and id>:after"),school,year,cls,
            " order by id limit :limit").param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(StaffAnnouncement.class).list();
    }
    @Transactional
    StaffAnnouncement exact(String actor,UUID school,UUID year,UUID cls,UUID notice) {
        return find(school,year,cls,notice,access(actor,school,year,cls,false),false);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffAnnouncement create(String actor,UUID school,NewAnnouncement input) {
        access(actor,school,input.yearId(),input.classId(),true);
        requireCurrentTransitionAccess(actor,school,input.yearId(),input.classId());
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into school_announcement(school_id,id,year_id,class_id,title,body)
            values(:school,:id,:year,:class,:title,:body)
            """).param("school",school).param("id",id).param("year",input.yearId()).param("class",input.classId())
            .param("title",plain(input.title(),false)).param("body",plain(input.body(),true)).update();
        requireCurrentTransitionAccess(actor,school,input.yearId(),input.classId());
        audit(actor,school,input.classId(),id,"announcements.draft.created");
        requireCurrentTransitionAccess(actor,school,input.yearId(),input.classId());
        var saved=find(school,input.yearId(),input.classId(),id,true,false);
        requireCurrentTransitionAccess(actor,school,input.yearId(),input.classId());
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffAnnouncement edit(String actor,UUID school,UUID year,UUID cls,UUID id,EditAnnouncement input) {
        // Preserve the initial existing scope and lock order. Following the
        // notice-row wait, use the same exact current proof as publication;
        // do not acquire a new assignment lock after the notice lock.
        access(actor,school,year,cls,true);
        requireCurrentTransitionAccess(actor,school,year,cls);
        final StaffAnnouncement current;
        try{current=find(school,year,cls,id,true,true);}
        catch(ResponseStatusException unavailable){
            requireCurrentTransitionAccess(actor,school,year,cls);
            throw unavailable;
        }
        requireCurrentTransitionAccess(actor,school,year,cls);
        if(current.revision()!=input.expectedRevision()||!current.state().equals("DRAFT")) throw conflict();
        db.sql("update school_announcement set title=:title,body=:body,revision=revision+1 where school_id=:school and id=:id")
            .param("school",school).param("id",id).param("title",plain(input.title(),false)).param("body",plain(input.body(),true)).update();
        requireCurrentTransitionAccess(actor,school,year,cls);
        audit(actor,school,cls,id,"announcements.draft.updated");
        requireCurrentTransitionAccess(actor,school,year,cls);
        var saved=find(school,year,cls,id,true,false);
        requireCurrentTransitionAccess(actor,school,year,cls);
        return saved;
    }
    @Transactional
    StaffAnnouncement transition(String actor,UUID school,UUID year,UUID cls,UUID id,AnnouncementPublication input) {
        var current=review(actor,school,year,cls,id,input.expectedRevision());
        boolean publish=input.state()==AnnouncementState.PUBLISHED;
        if(publish?!current.state().equals("DRAFT"):!current.state().equals("PUBLISHED")) throw conflict();
        db.sql("""
            update school_announcement set state=:state,revision=revision+1,published_at=coalesce(published_at,now())
            where school_id=:school and id=:id
            """).param("school",school).param("id",id).param("state",input.state().name()).update();
        audit(actor,school,cls,id,publish?"announcements.published":"announcements.withdrawn");
        var saved=find(school,year,cls,id,true,false);
        requireCurrentTransitionAccess(actor,school,year,cls);
        return saved;
    }

    private void requireCurrentTransitionAccess(String actor,UUID school,UUID year,UUID cls) {
        // Re-prove the same effective write scope in one fresh observation
        // after audit and readback. No new class advisory lock after the notice
        // lock: a broad manager may have lost that grant while waiting.
        boolean permitted=db.sql("""
            with effective as (
                select rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                  and not exists (
                    select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            )
            select exists(select 1 from effective where permission='announcements.manage')
              and exists (
                select 1 from school_module_catalog c
                left join school_module_setting setting on setting.school_id=:school and setting.module_key=c.module_key
                where c.module_key='announcements' and coalesce(setting.enabled,c.default_enabled))
              and case when :schoolWide then
                exists(select 1 from effective where permission='schools.modules.manage')
              else
                exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
                and (exists(select 1 from effective where permission='academics.manage')
                  or exists(select 1 from class_staff a
                      join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                      join school s on s.id=a.school_id and s.active
                      where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor))
              end
            """).param("school",school).param("actor",actor).param("schoolWide",cls==null)
            .param("year",year).param("class",cls).query(Boolean.class).single();
        if(!permitted) throw forbidden();
    }
    private static final String CURRENT_MEMBER = """
        select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
            where m.school_id=:school and m.subject=:actor and m.active) as active_member,
          coalesce((select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
              left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
              where c.module_key='announcements'),false) as module_enabled
        """;
    private record MemberAuthority(boolean activeMember,boolean moduleEnabled) {}
    private record MemberPageRow(boolean activeMember,boolean moduleEnabled,boolean linkedChild,
                                 UUID cursor,String title,String body,String audience,OffsetDateTime publishedAt) {}
    @Transactional(isolation=Isolation.READ_COMMITTED)
    MemberAnnouncementCapabilities memberCapabilities(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"announcements",true);
        requireMember(actor,school);
        // Observe module availability first so its relation locks are retained.
        enabled(school);
        var current=db.sql(CURRENT_MEMBER).param("school",school).param("actor",actor)
            .query(MemberAuthority.class).single();
        if(!current.activeMember()) throw forbidden();
        return new MemberAnnouncementCapabilities(current.moduleEnabled());
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<MemberAnnouncement> member(String actor,UUID school,UUID child,int limit,UUID after) {
        if(withdrawalClassAnnouncementFeedGuardEnabled){
            schools.scope(school);
            requireMember(actor,school);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        scope(school);
        requireMember(actor,school);
        if(child!=null&&!db.sql("""
            select exists(select 1 from guardian_relationship where school_id=:school and student_id=:child
              and subject=:actor and revoked_at is null)
            """).param("school",school).param("actor",actor).param("child",child).query(Boolean.class).single()) throw notFound();
        if(withdrawalClassAnnouncementFeedGuardEnabled)return guardedMember(actor,school,child,limit,after);
        // The initial bounded observation can wait while acquiring relation locks.
        // They are retained until transaction end. A second READ COMMITTED
        // snapshot proves the exact authority AND current published page together;
        // no first-snapshot notice, link, or class placement can escape.
        memberPage(actor,school,child,limit,after);
        var current=memberPage(actor,school,child,limit,after);
        return confirmedMemberPage(current);
    }
    private List<MemberAnnouncement> confirmedMemberPage(List<MemberPageRow> current){
        var authority=current.getFirst(); // the left join returns even an empty page
        if(!authority.activeMember()||!authority.moduleEnabled()) throw forbidden();
        if(!authority.linkedChild()) throw notFound();
        return current.stream().filter(row->row.cursor()!=null)
            .map(row->new MemberAnnouncement(row.cursor(),row.title(),row.body(),row.audience(),row.publishedAt())).toList();
    }
    // The member feed is a current class projection (not a historical
    // member archive). Staff exact record reads and all school-wide notices
    // remain their existing separately authorized paths. Publication time is
    // not an applicability date: compare the fixed onset at observation.
    private record NoticeFeedClock(LocalDate schoolDay,String timezone,OffsetDateTime observedAt,OffsetDateTime childVerified){}
    private record NoticeFeedScope(UUID studentId,UUID yearId,UUID classId,OffsetDateTime linkedAt){}
    private record NoticeFeedEvidence(NoticeFeedScope scope,WithdrawalParticipationEvidence.Observation observation){}
    private record NoticeFeedProof(NoticeFeedClock clock,List<NoticeFeedEvidence> evidence){
        boolean sameBasis(NoticeFeedProof other){
            return clock.schoolDay().equals(other.clock.schoolDay())&&clock.timezone().equals(other.clock.timezone())&&
                java.util.Objects.equals(clock.childVerified(),other.clock.childVerified())&&evidence.equals(other.evidence);
        }
    }
    private List<MemberAnnouncement> guardedMember(String actor,UUID school,UUID child,int limit,UUID after){
        var proof=noticeFeedProof(actor,school,child);
        var first=confirmedMemberPage(memberPage(actor,school,child,limit,after,proof));
        var fresh=noticeFeedProof(actor,school,child);
        if(!proof.sameBasis(fresh))throw noticeUnavailable();
        var confirmed=confirmedMemberPage(memberPage(actor,school,child,limit,after,fresh));
        if(!first.equals(confirmed)||!fresh.sameBasis(noticeFeedProof(actor,school,child)))throw noticeUnavailable();
        return confirmed;
    }
    private NoticeFeedClock noticeFeedClock(String actor,UUID school,UUID child){
        String childProof=child==null?"null::timestamptz":"""
            (select verified_at from guardian_relationship where school_id=:school and student_id=:child
                and subject=:actor and revoked_at is null)
            """;
        var q=db.sql("""
            with wall as materialized(select clock_timestamp() observed_at)
            select (wall.observed_at at time zone s.timezone)::date school_day,s.timezone,wall.observed_at,
            """+childProof+"""
             as child_verified from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            cross join wall where s.id=:school and s.active and exists(
                select 1 from school_module_catalog cat
                left join school_module_setting pref on pref.school_id=s.id and pref.module_key=cat.module_key
                where cat.module_key='announcements' and coalesce(pref.enabled,cat.default_enabled))
            """).param("school",school).param("actor",actor);
        if(child!=null)q.param("child",child);
        var clock=q.query(NoticeFeedClock.class).optional().orElseThrow(SchoolAnnouncementService::forbidden);
        if(child!=null&&clock.childVerified()==null)throw notFound();
        return clock;
    }
    private List<NoticeFeedScope> noticeScopes(String actor,UUID school,UUID child,LocalDate day){
        String relation=child==null?"student_account":"guardian_relationship";
        String linkedAt=child==null?"linked_at":"verified_at";
        var q=db.sql("""
            select p.student_id,p.year_id,p.class_id,l."""+linkedAt+"""
             as linked_at from student_placement p
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join """+" "+relation+" "+"""
             l on l.school_id=p.school_id and l.student_id=p.student_id and l.subject=:actor and l.revoked_at is null
            where p.school_id=:school and :day between y.starts_on and y.ends_on
              and exists(select 1 from school_announcement n where n.school_id=p.school_id and n.year_id=p.year_id
                  and n.class_id=p.class_id and n.state='PUBLISHED')
            """+(child==null?"":" and p.student_id=:child")+" "+"""
             order by p.student_id,p.year_id,p.class_id,l."""+linkedAt+" limit :bound")
            .param("school",school).param("actor",actor).param("day",day).param("bound",MAX_NOTICE_SCOPES+1);
        if(child!=null)q.param("child",child);
        var scopes=q.query(NoticeFeedScope.class).list();
        if(scopes.size()>MAX_NOTICE_SCOPES)throw noticeUnavailable();
        return scopes;
    }
    private NoticeFeedProof noticeFeedProof(String actor,UUID school,UUID child){
        var clock=noticeFeedClock(actor,school,child);
        var scopes=noticeScopes(actor,school,child,clock.schoolDay());
        // Members with no current class scope retain independent school-wide
        // notices, without consulting withdrawal evidence.
        if(!scopes.isEmpty()&&(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single()))throw noticeUnavailable();
        var evidence=new ArrayList<NoticeFeedEvidence>();
        for(var scope:scopes){
            var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
            var observation=WithdrawalParticipationEvidence.atInstant(db,exact,clock.observedAt().toInstant());
            if(observation==WithdrawalParticipationEvidence.Observation.SCOPE_ABSENT||
                observation==WithdrawalParticipationEvidence.Observation.UNVERIFIED_RECORDED_EVIDENCE)throw noticeUnavailable();
            evidence.add(new NoticeFeedEvidence(scope,observation));
        }
        // The evidence relation can wait. Reprove exact current member,
        // child link, clock/day and scope after it, without widening the read.
        var fresh=noticeFeedClock(actor,school,child);
        if(!clock.schoolDay().equals(fresh.schoolDay())||!clock.timezone().equals(fresh.timezone())||
            !java.util.Objects.equals(clock.childVerified(),fresh.childVerified())||
            !scopes.equals(noticeScopes(actor,school,child,fresh.schoolDay())))throw noticeUnavailable();
        return new NoticeFeedProof(clock,List.copyOf(evidence));
    }
    private static ResponseStatusException noticeUnavailable(){return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}
    private List<MemberPageRow> memberPage(String actor,UUID school,UUID child,int limit,UUID after) {
        return memberPage(actor,school,child,limit,after,null);
    }
    private List<MemberPageRow> memberPage(String actor,UUID school,UUID child,int limit,UUID after,NoticeFeedProof proof) {
        var allowed=proof==null?List.<NoticeFeedEvidence>of():proof.evidence().stream()
            .filter(v->v.observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF).toList();
        StringBuilder prefix=new StringBuilder("with ");
        if(proof!=null){
            prefix.append("allowed(student_id,year_id,class_id,linked_at) as (");
            if(allowed.isEmpty())prefix.append("select null::uuid,null::uuid,null::uuid,null::timestamptz where false");
            else{
                prefix.append("values ");
                for(int i=0;i<allowed.size();i++){
                    if(i!=0)prefix.append(",");
                    prefix.append("(cast(:s").append(i).append(" as uuid),cast(:y").append(i).append(" as uuid),cast(:c").append(i)
                        .append(" as uuid),cast(:l").append(i).append(" as timestamptz))");
                }
            }
            prefix.append("), ");
        }
        String relation=child==null?"student_account":"guardian_relationship";
        String exactChild=child==null?"":" and p.student_id=:child";
        String linked=child==null?"true":"""
            exists(select 1 from guardian_relationship g where g.school_id=:school
              and g.student_id=:child and g.subject=:actor and g.revoked_at is null)
            """;
        String linkedAt=child==null?"linked_at":"verified_at";
        String allowedScope=proof==null?"":" and exists(select 1 from allowed f where f.student_id=p.student_id and f.year_id=p.year_id and f.class_id=p.class_id and f.linked_at=link."+linkedAt+")";
        String clock=proof==null?"":" and sc.timezone=:zone and (statement_timestamp() at time zone sc.timezone)::date=:day";
        var q=db.sql(prefix+"""
            authority as (
            """+CURRENT_MEMBER+", "+linked+"""
             as linked_child)
            select a.active_member,a.module_enabled,a.linked_child,
              n.cursor,n.title,n.body,n.audience,n.published_at
            from authority a left join lateral (
              select n.id as cursor,n.title,n.body,case when n.class_id is null then 'SCHOOL' else 'CLASS' end as audience,n.published_at
              from school_announcement n join school sc on sc.id=n.school_id and sc.active
              join school_membership m on m.school_id=n.school_id and m.subject=:actor and m.active
              where a.active_member and a.module_enabled and a.linked_child
                and n.school_id=:school and n.state='PUBLISHED'
                and (n.class_id is null or exists(select 1 from student_placement p
                    join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                    join
                    """+relation+" "+"""
                    link on link.school_id=p.school_id and link.student_id=p.student_id and link.subject=:actor and link.revoked_at is null
                    where p.school_id=n.school_id and p.year_id=n.year_id and p.class_id=n.class_id
                      and (statement_timestamp() at time zone sc.timezone)::date between y.starts_on and y.ends_on
                    """+exactChild+allowedScope+clock+"))"+(after==null?"":" and n.id>:after")+"""
               order by n.id limit :limit
            ) n on true order by n.cursor
            """).param("school",school).param("actor",actor).param("limit",limit);
        if(child!=null)q.param("child",child);
        if(after!=null)q.param("after",after);
        if(proof!=null){
            q.param("zone",proof.clock().timezone()).param("day",proof.clock().schoolDay());
            for(int i=0;i<allowed.size();i++){
                var row=allowed.get(i).scope();
                q.param("s"+i,row.studentId()).param("y"+i,row.yearId()).param("c"+i,row.classId()).param("l"+i,row.linkedAt());
            }
        }
        return q.query(MemberPageRow.class).list();
    }
    private StaffAnnouncement review(String actor,UUID school,UUID year,UUID cls,UUID id,long revision) {
        access(actor,school,year,cls,true);
        var current=find(school,year,cls,id,true,true);
        access(actor,school,year,cls,true);
        if(current.revision()!=revision) throw conflict();
        return current;
    }
    private StaffAnnouncement find(UUID school,UUID year,UUID cls,UUID id,boolean manage,boolean locked) {
        return audience(STAFF+" and id=:id"+(manage?"":" and state='PUBLISHED'"),school,year,cls,locked?" for update":" for share")
            .param("id",id).query(StaffAnnouncement.class).optional().orElseThrow(SchoolAnnouncementService::notFound);
    }
    private JdbcClient.StatementSpec audience(String sql,UUID school,UUID year,UUID cls,String tail) {
        var q=db.sql(sql+(cls==null?" and class_id is null":" and year_id=:year and class_id=:class")+tail).param("school",school);
        return cls==null?q:q.param("year",year).param("class",cls);
    }
    private boolean access(String actor,UUID school,UUID year,UUID cls,boolean write) {
        if((year==null)!=(cls==null)) throw invalid();
        scope(school);
        boolean mayManage=schools.hasPermission(actor,school,MANAGE);
        if(!mayManage&&(write||!schools.hasPermission(actor,school,READ))) throw forbidden();
        if(cls==null) {
            boolean global=mayManage&&schools.hasPermission(actor,school,"schools.modules.manage");
            if(write&&!global) throw forbidden();
            return global;
        }
        boolean broadWrite=schools.hasPermission(actor,school,"academics.manage");
        boolean broadRead=broadWrite||schools.hasPermission(actor,school,"academics.read");
        boolean assigned=false;
        if(!broadRead||(mayManage&&!broadWrite)) {
            ClassStaffService.scopedLock(db,school,year,cls,actor,true);
            assigned=classStaff.assigned(actor,school,year,cls,false);
        }
        boolean manage=mayManage&&(broadWrite||assigned);
        if(write?!manage:(!broadRead&&!assigned)) throw forbidden();
        if(!db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """).param("school",school).param("year",year).param("class",cls).query(Boolean.class).single()) throw notFound();
        return manage;
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"announcements",true);
        if(!enabled(school)) throw forbidden();
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='announcements'
            """).param("school",school).query(Boolean.class).single();
    }
    private void requireMember(String actor,UUID school) {
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
              where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
    }
    private static String plain(String raw,boolean multiline) {
        String value=raw.strip();
        if(value.isEmpty()||value.codePoints().anyMatch(ch->Character.isISOControl(ch)&&
            !(multiline&&(ch=='\n'||ch=='\r'||ch=='\t')))) throw invalid();
        return value;
    }
    private void audit(String actor,UUID school,UUID cls,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:class)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("class",cls).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException invalid() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
}
