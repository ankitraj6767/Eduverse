package com.eduverse;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/audit-events")
class SchoolAuditTimeline {
    private final SchoolAuditTimelineService audit;
    SchoolAuditTimeline(SchoolAuditTimelineService audit) { this.audit=audit; }

    @GetMapping
    ResponseEntity<List<SchoolAuditEntry>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE_TIME) OffsetDateTime from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE_TIME) OffsetDateTime to,
        @RequestParam(required=false) @Pattern(regexp="^[a-z][a-z0-9.-]{0,39}$") String prefix,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) @Size(min=1,max=128) String after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(audit.read(SchoolDirectory.subject(jwt),school,from,to,prefix,limit,after));
    }
}

record SchoolAuditEntry(String cursor,String action,OffsetDateTime occurredAt) {}
record SchoolAuditCursor(OffsetDateTime time,UUID id) {
    String encode() {
        String clear=time.withOffsetSameInstant(ZoneOffset.UTC)+"~"+id;
        return Base64.getUrlEncoder().withoutPadding().encodeToString(clear.getBytes(StandardCharsets.UTF_8));
    }

    static SchoolAuditCursor parse(String encoded) {
        if(encoded==null) return null;
        try {
            String[] pair=new String(Base64.getUrlDecoder().decode(encoded),StandardCharsets.UTF_8).split("~",-1);
            if(pair.length!=2) throw new IllegalArgumentException();
            var value=new SchoolAuditCursor(OffsetDateTime.parse(pair[0]),UUID.fromString(pair[1]));
            if(!value.encode().equals(encoded)) throw new IllegalArgumentException();
            return value;
        } catch(IllegalArgumentException|java.time.DateTimeException invalid) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
    }
}

record SchoolAuditWindow(OffsetDateTime from, OffsetDateTime to, SchoolAuditCursor cursor) {
    // PostgreSQL/JDBC bindings must never silently turn an extreme Java date into
    // infinity, or round a sub-microsecond page boundary to a different event.
    private static final OffsetDateTime MIN = OffsetDateTime.parse("0001-01-01T00:00:00Z");
    private static final OffsetDateTime MAX = OffsetDateTime.parse("+10000-01-01T00:00:00Z");

    static SchoolAuditWindow parse(OffsetDateTime from, OffsetDateTime to, String after) {
        if (!databaseBoundary(from) || !databaseBoundary(to) || !from.isBefore(to)
            || Duration.between(from, to).compareTo(Duration.ofDays(31)) > 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        var cursor = SchoolAuditCursor.parse(after);
        if (cursor != null && (!databaseBoundary(cursor.time()) || cursor.time().isBefore(from)
            || !cursor.time().isBefore(to))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        return new SchoolAuditWindow(from.withOffsetSameInstant(ZoneOffset.UTC),
            to.withOffsetSameInstant(ZoneOffset.UTC), cursor);
    }

    private static boolean databaseBoundary(OffsetDateTime value) {
        return !value.isBefore(MIN) && value.isBefore(MAX) && value.getNano() % 1_000 == 0;
    }
}

@Service
class SchoolAuditTimelineService {
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolAuditTimelineService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<SchoolAuditEntry> read(String actor,UUID school,OffsetDateTime from,OffsetDateTime to,String prefix,int limit,String after) {
        schools.scope(school);
        schools.require(actor,school,"audit.events.read");
        var window=SchoolAuditWindow.parse(from,to,after);
        var cursor=window.cursor();
        var sql="""
            select id,action,occurred_at from audit_event
            where school_id=:school and occurred_at>=:from and occurred_at<:to
            """+(prefix==null?"":" and starts_with(action,:prefix)")
             +(cursor==null?"":" and (occurred_at,id)<(:afterTime,:afterId)")+" order by occurred_at desc,id desc limit :limit";
        var query=db.sql(sql).param("school",school).param("from",window.from()).param("to",window.to()).param("limit",limit);
        if(prefix!=null) query.param("prefix",prefix);
        if(cursor!=null) query.param("afterTime",cursor.time()).param("afterId",cursor.id());
        return query.query((r,n)->{
            OffsetDateTime instant=r.getObject("occurred_at",OffsetDateTime.class).withOffsetSameInstant(ZoneOffset.UTC);
            return new SchoolAuditEntry(new SchoolAuditCursor(instant,r.getObject("id",UUID.class)).encode(),
                r.getString("action"),instant);
        }).list();
    }
}
