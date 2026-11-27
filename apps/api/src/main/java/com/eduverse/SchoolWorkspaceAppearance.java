package com.eduverse;

import java.util.Optional;
import java.util.UUID;
import java.util.regex.Pattern;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
class SchoolWorkspaceAppearance {
    private static final Pattern CANONICAL_SCHOOL = Pattern.compile("[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}");
    private static final CacheControl PRIVATE = CacheControl.noStore().cachePrivate();
    private final SchoolWorkspaceAppearanceService appearance;

    SchoolWorkspaceAppearance(SchoolWorkspaceAppearanceService appearance) {
        this.appearance=appearance;
    }

    @GetMapping("/api/v1/schools/{school}/workspace-appearance")
    ResponseEntity<WorkspaceAppearance> read(@AuthenticationPrincipal Jwt jwt,@PathVariable String school) {
        String actor=SchoolDirectory.subject(jwt);
        if(!CANONICAL_SCHOOL.matcher(school).matches())
            return ResponseEntity.badRequest().cacheControl(PRIVATE).build();
        var selected=appearance.read(actor,UUID.fromString(school));
        if(selected.isEmpty()) return ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(PRIVATE).build();
        return ResponseEntity.ok().cacheControl(PRIVATE).body(selected.get());
    }
}

record WorkspaceAppearance(UUID schoolId,int schemaVersion,String accent) {}

@Service
class SchoolWorkspaceAppearanceService {
    private static final Pattern ACCENT = Pattern.compile("#[0-9a-fA-F]{6}");
    private final JdbcClient db;

    SchoolWorkspaceAppearanceService(JdbcClient db) {
        this.db=db;
    }

    @Transactional(readOnly=true)
    Optional<WorkspaceAppearance> read(String actor,UUID school) {
        // Exact active school, active membership and committed color use the same
        // database statement. Public directory and branding editor gates are separate.
        return db.sql("""
            select s.id,s.brand_color
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            where s.id=:school and s.active
            """).param("actor",actor).param("school",school).query((row,index)->{
                String accent=row.getString("brand_color");
                // Storage already requires this shape. Never emit a corrupt representation
                // or infer a fallback profile when the stored accent cannot be read safely.
                if(accent==null||!ACCENT.matcher(accent).matches())
                    throw new ResponseStatusException(HttpStatus.INTERNAL_SERVER_ERROR);
                return new WorkspaceAppearance(row.getObject("id",UUID.class),1,accent);
            }).optional();
    }
}
