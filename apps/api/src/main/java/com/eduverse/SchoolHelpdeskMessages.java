package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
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
class SchoolHelpdeskMessages {
    private static final String OWN="/my-helpdesk/tickets/{ticket}/messages";
    private static final String QUEUE="/helpdesk/queue/{ticket}/messages";
    private final HelpdeskMessageService service;
    SchoolHelpdeskMessages(HelpdeskMessageService service) { this.service=service; }

    @GetMapping(OWN)
    ResponseEntity<List<HelpdeskMessage>> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(defaultValue="0") @Min(0) @Max(1000) long after) {
        return reply(HttpStatus.OK,service.list(SchoolDirectory.subject(jwt),school,ticket,HelpdeskMessageSide.MEMBER,limit,after));
    }

    @PostMapping(OWN)
    ResponseEntity<HelpdeskMessage> appendOwn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket,@Valid @RequestBody AppendHelpdeskMessage input) {
        return append(SchoolDirectory.subject(jwt),school,ticket,HelpdeskMessageSide.MEMBER,input);
    }

    @GetMapping(QUEUE)
    ResponseEntity<List<HelpdeskMessage>> queue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(defaultValue="0") @Min(0) @Max(1000) long after) {
        return reply(HttpStatus.OK,service.list(SchoolDirectory.subject(jwt),school,ticket,HelpdeskMessageSide.SUPPORT,limit,after));
    }

    @PostMapping(QUEUE)
    ResponseEntity<HelpdeskMessage> appendQueue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID ticket,@Valid @RequestBody AppendHelpdeskMessage input) {
        return append(SchoolDirectory.subject(jwt),school,ticket,HelpdeskMessageSide.SUPPORT,input);
    }

    private ResponseEntity<HelpdeskMessage> append(String actor,UUID school,UUID ticket,HelpdeskMessageSide side,AppendHelpdeskMessage input) {
        var result=service.append(actor,school,ticket,side,input);
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.message());
    }
    private static <T> ResponseEntity<T> reply(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

enum HelpdeskMessageSide { MEMBER, SUPPORT }
record HelpdeskMessage(UUID id,long sequence,String authorKind,String body,OffsetDateTime createdAt) {}
record AppendedHelpdeskMessage(HelpdeskMessage message,boolean created) {}
record AppendHelpdeskMessage(@NotNull UUID operationId,
    @JsonDeserialize(using=HelpdeskNoteText.class) @NotBlank @Size(max=2400) String body) {}

final class HelpdeskNoteText extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_STRING)) return context.reportInputMismatch(String.class,"Expected helpdesk note text");
        return parser.getText();
    }
}
record HelpdeskMessageTicket(String state,String assignedSubject) {}

@Service
class HelpdeskMessageService {
    private static final String FIELDS="id,seq as sequence,author_kind,body,created_at";
    private static final String NOTES=" from helpdesk_ticket_message where school_id=:school and ticket_id=:ticket";
    private final JdbcClient db;
    private final SchoolService schools;
    HelpdeskMessageService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<HelpdeskMessage> list(String actor,UUID school,UUID ticket,HelpdeskMessageSide side,int limit,long after) {
        module(school);
        access(actor,school,side,false);
        lock(actor,school,ticket,side,false);
        access(actor,school,side,false);
        return ticket(db.sql("select "+FIELDS+NOTES+" and seq>:after order by seq limit :limit"),school,ticket)
            .param("after",after).param("limit",limit).query(HelpdeskMessage.class).list();
    }

    @Transactional
    AppendedHelpdeskMessage append(String actor,UUID school,UUID id,HelpdeskMessageSide side,AppendHelpdeskMessage input) {
        module(school);
        access(actor,school,side,true);
        // V59 ticket mutations use this same exact parent row. State checks,
        // replay, ordering and append are linearized without changing that row.
        var parent=lock(actor,school,id,side,true);
        access(actor,school,side,true);
        if(side==HelpdeskMessageSide.SUPPORT) {
            if(!parent.state().equals("IN_PROGRESS")) throw conflict();
            if(!actor.equals(parent.assignedSubject())) throw forbidden();
        } else if(!parent.state().equals("OPEN")&&!parent.state().equals("IN_PROGRESS")) throw conflict();

        String body=plain(input.body());
        var prior=ticket(db.sql("select "+FIELDS+NOTES+" and author_subject=:actor and operation_id=:operation"),school,id)
            .param("actor",actor).param("operation",input.operationId()).query(HelpdeskMessage.class).optional();
        if(prior.isPresent()) {
            var saved=prior.get();
            if(!saved.authorKind().equals(side.name())||!saved.body().equals(body)) throw conflict();
            return new AppendedHelpdeskMessage(saved,false);
        }
        long next=ticket(db.sql("select coalesce(max(seq),0)+1"+NOTES),school,id).query(Long.class).single();
        if(next>1000) throw conflict();
        var saved=ticket(db.sql("""
            insert into helpdesk_ticket_message(school_id,ticket_id,id,seq,author_subject,author_kind,operation_id,body)
            values(:school,:ticket,:id,:seq,:actor,:side,:operation,:body) returning
            """+FIELDS),school,id).param("id",UUID.randomUUID()).param("seq",next).param("actor",actor)
            .param("side",side.name()).param("operation",input.operationId()).param("body",body)
            .query(HelpdeskMessage.class).single();
        audit(actor,school,id,saved.id(),saved.createdAt());
        return new AppendedHelpdeskMessage(saved,true);
    }

    private HelpdeskMessageTicket lock(String actor,UUID school,UUID id,HelpdeskMessageSide side,boolean writing) {
        var q=ticket(db.sql("""
            select state,assigned_subject from helpdesk_ticket where school_id=:school and id=:ticket
            """+(side==HelpdeskMessageSide.MEMBER?" and creator_subject=:actor":"")+(writing?" for update":" for share")),school,id);
        if(side==HelpdeskMessageSide.MEMBER) q.param("actor",actor);
        return q.query(HelpdeskMessageTicket.class).optional().orElseThrow(HelpdeskMessageService::notFound);
    }

    private void module(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"helpdesk",true);
        if(!db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting setting
              on setting.school_id=:school and setting.module_key=catalog.module_key where catalog.module_key='helpdesk'
            """).param("school",school).query(Boolean.class).single()) throw forbidden();
    }
    private void access(String actor,UUID school,HelpdeskMessageSide side,boolean writing) {
        if(side==HelpdeskMessageSide.SUPPORT) {
            if(!writing) {
                schools.require(actor,school,"helpdesk.queue.read");
                return;
            }
            // Read and manage must coexist in one statement snapshot. The
            // outer helpdesk module lock already holds availability stable.
            if(!db.sql("""
                select count(distinct p.permission)=2
                from school_membership m join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission p on p.school_id=mr.school_id and p.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                  and p.permission in ('helpdesk.queue.read','helpdesk.queue.manage')
                """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
        } else if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
               where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw forbidden();
    }
    private static JdbcClient.StatementSpec ticket(JdbcClient.StatementSpec q,UUID school,UUID ticket) {
        return q.param("school",school).param("ticket",ticket);
    }
    private static String plain(String input) {
        var normalized=input.replace("\r\n","\n");
        if(normalized.strip().isEmpty()||normalized.codePoints().anyMatch(c->Character.isISOControl(c)&&c!='\n'&&c!='\t'))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return normalized.strip();
    }
    private void audit(String actor,UUID school,UUID ticket,UUID id,OffsetDateTime occurredAt) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,'helpdesk.message.appended',:id,:ticket,:when)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("ticket",ticket).param("when",occurredAt).update();
    }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
