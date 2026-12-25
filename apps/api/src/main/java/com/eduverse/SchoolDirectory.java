package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.util.List;
import java.util.Locale;
import java.util.IllformedLocaleException;
import java.time.ZoneId;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.http.CacheControl;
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
@RequestMapping("/api/v1")
class SchoolDirectory {
    private final SchoolService service;

    SchoolDirectory(SchoolService service) { this.service = service; }

    @GetMapping("/public/schools/{slug}")
    SchoolBrand publicSchool(@PathVariable @Pattern(regexp="[a-z0-9]+(-[a-z0-9]+)*") @Size(max=63) String slug) {
        return service.publicSchool(slug);
    }

    @GetMapping("/me/schools")
    List<SchoolMembership> schools(@AuthenticationPrincipal Jwt jwt) {
        return service.schools(subject(jwt));
    }

    @GetMapping("/schools/{id}/students")
    List<StudentSummary> students(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=40) String after) {
        return service.students(subject(jwt), id, limit, after);
    }

    @PostMapping("/schools/{id}/students")
    @ResponseStatus(HttpStatus.CREATED)
    StudentSummary add(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @Valid @RequestBody CreateStudent body) {
        try {
            return service.add(subject(jwt), id, body);
        } catch (DuplicateKeyException ignored) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Student number already exists");
        }
    }

    @GetMapping("/schools/{id}/branding")
    ResponseEntity<BrandConfiguration> branding(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.branding(subject(jwt), id));
    }

    @PutMapping("/schools/{id}/branding")
    BrandConfiguration reviseBranding(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @Valid @RequestBody ReviseBrand body) {
        return service.reviseBranding(subject(jwt), id, body);
    }

    static String subject(Jwt jwt) {
        String subject = jwt.getSubject();
        if (subject == null || subject.isBlank() || subject.length() > 255) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        }
        return subject;
    }
}

record SchoolBrand(String slug, String displayName, String brandColor, String timezone, String locale) {}
record SchoolMembership(UUID id, String slug, String displayName, List<String> permissions) {}
record StudentSummary(UUID id, String studentNumber, String displayName) {}
record CreateStudent(@NotBlank @Pattern(regexp="[A-Za-z0-9][A-Za-z0-9._-]{0,39}") String studentNumber,
                     @NotBlank @Size(max=160) String displayName) {}

record BrandConfiguration(String slug, String displayName, String brandColor, String timezone,
                          String locale, boolean publicEnabled, long brandRevision) {}
record ReviseBrand(@NotBlank @Size(max=160) String displayName,
                   @NotBlank @Pattern(regexp="#[0-9A-Fa-f]{6}") String brandColor,
                   @NotBlank @Size(max=64) String timezone,
                   @NotBlank @Size(max=35) String locale,
                   @NotNull Boolean publicEnabled,
                   @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolService {
    private final JdbcClient db;
    SchoolService(JdbcClient db) { this.db = db; }

    SchoolBrand publicSchool(String slug) {
        return db.sql("""
            select slug, display_name, brand_color, timezone, locale
            from school where slug=:slug and public_enabled and active
            """).param("slug", slug).query(SchoolBrand.class).optional()
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    List<SchoolMembership> schools(String subject) {
        return db.sql("""
            select s.id, s.slug, s.display_name,
                coalesce(array_agg(distinct rp.permission order by rp.permission)
                    filter (where rp.permission is not null and coalesce(setting.enabled,module.default_enabled,true)), array[]::varchar[]) as permissions
            from school_membership m join school s on s.id=m.school_id
            left join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            left join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog module on module.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting setting on setting.school_id=s.id
                and setting.module_key=module.module_key
            where m.subject=:subject and m.active and s.active
            group by s.id order by s.slug
            """).param("subject",subject).query((rs, row) -> new SchoolMembership(
                rs.getObject("id",UUID.class),rs.getString("slug"),rs.getString("display_name"),
                List.of((String[])rs.getArray("permissions").getArray()))).list();
    }

    @Transactional
    List<StudentSummary> students(String subject, UUID school, int limit, String after) {
        require(subject, school, "students.read");
        scope(school);
        return db.sql("""
            select id, student_number, display_name from student
            where school_id=:school and student_number > :after
            order by student_number limit :limit
            """).param("school",school).param("after",after).param("limit",limit)
            .query(StudentSummary.class).list();
    }

    @Transactional
    StudentSummary add(String subject, UUID school, CreateStudent body) {
        require(subject, school, "students.create");
        scope(school);
        UUID id = UUID.randomUUID();
        String name = studentDisplayName(body.displayName());
        db.sql("""
            insert into student(school_id,id,student_number,display_name) values(:school,:id,:number,:name)
            """).param("school",school).param("id",id).param("number",body.studentNumber()).param("name",name).update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,'student.created',:resource)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",subject).param("resource",id).update();
        return new StudentSummary(id, body.studentNumber(), name);
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    BrandConfiguration branding(String subject, UUID school) {
        require(subject, school, "schools.brand.configure");
        var selected=db.sql("""
            select slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision
            from school where id=:school and active
            """).param("school",school).query(BrandConfiguration.class).optional();
        // The exact private projection is not authority. Observe the same
        // current grant (including active membership/school) after the read.
        require(subject, school, "schools.brand.configure");
        return selected.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    BrandConfiguration reviseBranding(String subject, UUID school, ReviseBrand body) {
        require(subject, school, "schools.brand.configure");
        String locale;
        try {
            Locale value = new Locale.Builder().setLanguageTag(body.locale()).build();
            if (value.getLanguage().isEmpty()) throw new IllformedLocaleException();
            locale = value.toLanguageTag();
        } catch (IllformedLocaleException invalid) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid locale");
        }
        if (!ZoneId.getAvailableZoneIds().contains(body.timezone())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid timezone");
        }
        String displayName=schoolDisplayName(body.displayName());
        scope(school);
        var changed = db.sql("""
            update school set display_name=:name,brand_color=:color,timezone=:zone,locale=:locale,
                public_enabled=:published,brand_revision=brand_revision+1
            where id=:school and active and brand_revision=:revision
            returning slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision
            """).param("name",displayName).param("color",body.brandColor())
            .param("zone",body.timezone()).param("locale",locale).param("published",body.publicEnabled())
            .param("school",school).param("revision",body.expectedRevision())
            .query(BrandConfiguration.class).optional()
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.CONFLICT, "Brand revision changed"));
        // The school CAS may have waited on the exact row. Neither that
        // lock nor the following audit stabilizes the actor's current grant.
        require(subject, school, "schools.brand.configure");
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,'school.branding.updated',:school)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",subject).update();
        // A late denial rolls back both the branding/publication setting
        // and its audit. No additional role lock or policy is introduced.
        require(subject, school, "schools.brand.configure");
        return changed;
    }

    static String schoolDisplayName(String value) {
        return checkedDisplayName(value,"Invalid school display name");
    }

    static String studentDisplayName(String value) {
        return checkedDisplayName(value,"Invalid student display name");
    }

    private static String checkedDisplayName(String value,String message) {
        String name=value.strip();
        // PostgreSQL text rejects NUL; JDBC replaces malformed UTF-16 before storing it.
        if(name.codePoints().anyMatch(codePoint->codePoint==0||Character.getType(codePoint)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,message);
        return name;
    }

    void scope(UUID school) {
        db.sql("select set_config('eduverse.school_id', :school, true)")
            .param("school",school.toString()).query(String.class).single();
    }

    void require(String subject, UUID school, String permission) {
        if (!hasPermission(subject,school,permission)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    boolean hasPermission(String subject, UUID school, String permission) {
        return permission(subject,school,permission,false);
    }

    boolean hasConfiguredPermission(String subject, UUID school, String permission) {
        return permission(subject,school,permission,true);
    }

    private boolean permission(String subject, UUID school, String permission,boolean ignoreAvailability) {
        return db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission
                    and (:ignoreAvailability or not exists (
                        select 1 from school_module_catalog module
                        left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                        where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled)))
            )
            """).param("school",school).param("subject",subject).param("permission",permission)
            .param("ignoreAvailability",ignoreAvailability).query(Boolean.class).single();
    }
}
