package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/sports/teams")
class SchoolSportsTeams {
    private final SchoolSportsTeamCatalogue catalogue;
    SchoolSportsTeams(SchoolSportsTeamCatalogue catalogue) { this.catalogue = catalogue; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<List<SchoolSportsTeamRow>> list(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID school,
            @RequestParam MultiValueMap<String,String> query) {
        SportsTeamCatalogueInput.Page page;
        try { page = SportsTeamCatalogueInput.page(query); }
        catch (IllegalArgumentException invalid) { throw new ResponseStatusException(HttpStatus.BAD_REQUEST); }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(catalogue.list(SchoolDirectory.subject(jwt),school,page));
    }

    @PostMapping(consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<SchoolSportsTeamReceipt> create(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID school,
            @RequestBody NewSchoolSportsTeam input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(catalogue.create(SchoolDirectory.subject(jwt),school,input.team()));
    }
}

record SchoolSportsTeamRow(UUID id, String code, String label, long revision) {}
record SchoolSportsTeamReceipt(UUID id, long revision) {}

@JsonDeserialize(using=NewSchoolSportsTeam.Decode.class)
record NewSchoolSportsTeam(SportsTeamCatalogueInput.Team team) {
    static final class Decode extends JsonDeserializer<NewSchoolSportsTeam> {
        @Override public NewSchoolSportsTeam deserialize(JsonParser parser, DeserializationContext context) throws IOException {
            if (!parser.isExpectedStartObjectToken()) return invalid(context);
            String code = null, label = null;
            while (parser.nextToken() == JsonToken.FIELD_NAME) {
                String field = parser.currentName();
                if (parser.nextToken() != JsonToken.VALUE_STRING) return invalid(context);
                switch (field) {
                    case "code" -> {
                        if (code != null || parser.getTextLength() > 64) return invalid(context);
                        code = parser.getText();
                    }
                    case "label" -> {
                        if (label != null || parser.getTextLength() > 300) return invalid(context);
                        label = parser.getText();
                    }
                    default -> { return invalid(context); }
                }
            }
            if (parser.currentToken() != JsonToken.END_OBJECT || parser.nextToken() != null) return invalid(context);
            try { return new NewSchoolSportsTeam(SportsTeamCatalogueInput.team(code,label)); }
            catch (IllegalArgumentException invalid) { return invalid(context); }
        }

        private static NewSchoolSportsTeam invalid(DeserializationContext context) throws IOException {
            return context.reportInputMismatch(NewSchoolSportsTeam.class,"Expected exactly one code and one label");
        }
    }
}

@Service
class SchoolSportsTeamCatalogue {
    private static final String MODULE = "sports", READ = "sports.teams.read", MANAGE = "sports.teams.manage";
    private static final String LIST = "select id,code,label,revision from school_sports_team where school_id=:school";
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolSportsTeamCatalogue(JdbcClient db, SchoolService schools) { this.db = db; this.schools = schools; }

    @Transactional
    List<SchoolSportsTeamRow> list(String actor, UUID school, SportsTeamCatalogueInput.Page page) {
        access(actor,school,false);
        var query = db.sql(LIST+(page.after()==null ? "" : " and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",page.limit());
        if (page.after()!=null) query.param("after",page.after());
        var result = query.query(SchoolSportsTeamRow.class).list();
        require(actor,school,false);
        return result;
    }

    @Transactional
    SchoolSportsTeamReceipt create(String actor, UUID school, SportsTeamCatalogueInput.Team team) {
        access(actor,school,true);
        UUID id = UUID.randomUUID();
        int inserted = db.sql("""
            insert into school_sports_team(school_id,id,code,label)
            values (:school,:id,:code,:label) on conflict (school_id,code) do nothing
            """).param("school",school).param("id",id).param("code",team.code()).param("label",team.label()).update();
        // The insert may wait on another registration; revoked authority must not become a receipt or audit.
        require(actor,school,true);
        if (inserted != 1) throw new ResponseStatusException(HttpStatus.CONFLICT);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,'sports.team.created',:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("id",id).update();
        require(actor,school,true);
        return new SchoolSportsTeamReceipt(id,0);
    }

    private void access(String actor, UUID school, boolean manage) {
        schools.scope(school);
        require(actor,school,manage);
        SchoolModuleService.lock(db,school,MODULE,true);
        require(actor,school,manage);
    }

    private void require(String actor, UUID school, boolean manage) {
        schools.require(actor,school,READ);
        if (manage) schools.require(actor,school,MANAGE);
    }
}
