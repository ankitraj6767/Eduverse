package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import java.io.IOException;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/modules")
class SchoolModules {
    private final SchoolModuleService modules;
    SchoolModules(SchoolModuleService modules) { this.modules=modules; }

    @GetMapping
    List<SchoolModule> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return modules.list(SchoolDirectory.subject(jwt),school);
    }

    @PutMapping("/{module}")
    SchoolModule save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable String module,
            @Valid @RequestBody ModuleUpdate body) {
        return modules.save(SchoolDirectory.subject(jwt),school,module,body);
    }
}

record SchoolModule(String key,boolean enabled,long revision) {}
record ModuleUpdate(
    @JsonDeserialize(using=ModuleEnabledToken.class) @NotNull Boolean enabled,
    @JsonDeserialize(using=ModuleRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

// A feature switch and its compare-and-set revision must be exact JSON scalars.
final class ModuleEnabledToken extends JsonDeserializer<Boolean> {
    @Override public Boolean deserialize(JsonParser parser,DeserializationContext context)throws IOException {
        return switch(parser.currentToken()) {
            case VALUE_TRUE -> true;
            case VALUE_FALSE -> false;
            default -> context.reportInputMismatch(Boolean.class,"Expected a JSON boolean for enabled");
        };
    }
}
final class ModuleRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
            return context.reportInputMismatch(Long.class,"Expected a JSON integer for expectedRevision");
        return parser.getLongValue();
    }
}

@Service
class SchoolModuleService {
    private static final String MANAGE="schools.modules.manage";
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolModuleService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true)
    List<SchoolModule> list(String actor,UUID school) {
        schools.require(actor,school,MANAGE);
        return db.sql("""
            select catalog.module_key as key,coalesce(setting.enabled,catalog.default_enabled) as enabled,
                coalesce(setting.revision,0) as revision
            from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            order by catalog.module_key
            """).param("school",school).query(SchoolModule.class).list();
    }

    @Transactional
    SchoolModule save(String actor,UUID school,String module,ModuleUpdate body) {
        schools.require(actor,school,MANAGE);
        if (!db.sql("select exists(select 1 from school_module_catalog where module_key=:key)")
            .param("key",module).query(Boolean.class).single()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        // Weekly Daycare needs separate reviewed activation; generic managers may still disable it.
        if ("daycare".equals(module) && !Boolean.FALSE.equals(body.enabled()))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        lock(db,school,module,false);
        schools.require(actor,school,MANAGE);
        schools.scope(school);
        var query=body.expectedRevision()==0 ? """
            insert into school_module_setting(school_id,module_key,enabled,revision)
            values(:school,:module,:enabled,1) on conflict do nothing
            returning module_key as key,enabled,revision
            """ : """
            update school_module_setting set enabled=:enabled,revision=revision+1
            where school_id=:school and module_key=:module and revision=:expected
            returning module_key as key,enabled,revision
            """;
        var change=db.sql(query).param("school",school).param("module",module).param("enabled",body.enabled());
        if (body.expectedRevision()!=0) change.param("expected",body.expectedRevision());
        var result=change.query(SchoolModule.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.CONFLICT,"Module setting changed; reload before saving"));
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,:action,:school)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action","school.module."+module+(result.enabled()?".enabled":".disabled")).update();
        return result;
    }

    static void lock(JdbcClient db,UUID school,String module,boolean shared) {
        String operation=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+operation+"(hashtextextended(:key,0))) as module_lock")
            .param("key","eduverse:school-module:"+school+":"+module).query(Integer.class).single();
    }
}
