package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import jakarta.servlet.http.HttpServletRequest;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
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
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/facilities")
class SchoolFacilities {
    static final String CATS="/categories", CAT=CATS+"/{category}", ROOMS=CAT+"/items", ROOM=ROOMS+"/{facility}",
        BOOKINGS=ROOM+"/reservations";
    private final SchoolFacilityService service;
    SchoolFacilities(SchoolFacilityService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<FacilityCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(CATS)
    ResponseEntity<List<FacilityCategory>> categories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.categories(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(CATS)
    ResponseEntity<FacilityReceipt> category(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody FacilityInput body) {
        body.exact("code","label");
        return result(HttpStatus.CREATED,service.createCategory(SchoolDirectory.subject(jwt),school,body.code("code",true),body.text("label")));
    }
    @PutMapping(CAT)
    ResponseEntity<FacilityReceipt> editCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestBody FacilityInput body) {
        body.exact("label","enabled","expectedRevision");
        return ok(service.editCategory(SchoolDirectory.subject(jwt),school,category,body.text("label"),body.bool("enabled"),body.revision()));
    }
    @GetMapping(ROOMS)
    ResponseEntity<List<PrivateFacility>> facilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.facilities(SchoolDirectory.subject(jwt),school,category,limit,after));
    }
    @PostMapping(ROOMS)
    ResponseEntity<FacilityReceipt> facility(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestBody FacilityInput body) {
        body.exact("code","label","capacity");
        return result(HttpStatus.CREATED,service.createFacility(SchoolDirectory.subject(jwt),school,category,
            body.code("code",false),body.text("label"),body.capacity()));
    }
    @GetMapping(ROOM)
    ResponseEntity<PrivateFacility> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility) {
        return ok(service.facility(SchoolDirectory.subject(jwt),school,category,facility));
    }
    @PutMapping(ROOM+"/details")
    ResponseEntity<FacilityReceipt> editFacility(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@RequestBody FacilityInput body) {
        body.exact("label","capacity","expectedRevision");
        return ok(service.editFacility(SchoolDirectory.subject(jwt),school,category,facility,body.text("label"),body.capacity(),body.revision()));
    }
    @PutMapping(ROOM+"/state")
    ResponseEntity<FacilityReceipt> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID facility,@RequestBody FacilityInput body) {
        body.exact("state","expectedRevision");
        return ok(service.state(SchoolDirectory.subject(jwt),school,category,facility,body.state(),body.revision()));
    }
    @GetMapping(BOOKINGS)
    ResponseEntity<List<PrivateFacilityBooking>> schedule(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.schedule(SchoolDirectory.subject(jwt),school,category,facility,from,to,limit,after));
    }
    @PostMapping(BOOKINGS)
    ResponseEntity<FacilityReceipt> book(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,@RequestBody FacilityInput body) {
        body.exact("startsAt","endsAt","operationId");
        var booked=service.book(SchoolDirectory.subject(jwt),school,category,facility,
            body.offset("startsAt"),body.offset("endsAt"),body.operation());
        return result(booked.created()?HttpStatus.CREATED:HttpStatus.OK,booked.receipt());
    }
    @GetMapping(BOOKINGS+"/mine/upcoming")
    ResponseEntity<OwnUpcomingFacilityReservations> ownUpcoming(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,@RequestParam MultiValueMap<String,String> dates) {
        try {
            if(!dates.keySet().equals(Set.of("from","to")))throw SchoolFacilityService.invalid();
            return ok(service.ownUpcoming(SchoolDirectory.subject(jwt),school,category,facility,
                exactDay(dates.get("from")),exactDay(dates.get("to"))));
        } catch(ResponseStatusException denied) {
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        }
    }
    private static LocalDate exactDay(List<String> values) {
        if(values==null||values.size()!=1||!values.getFirst().matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))
            throw SchoolFacilityService.invalid();
        try {return LocalDate.parse(values.getFirst());}
        catch(java.time.format.DateTimeParseException malformed) {throw SchoolFacilityService.invalid();}
    }
    @GetMapping(BOOKINGS+"/{reservation}/own-cancellation")
    ResponseEntity<OwnFacilityCancellation> ownCancellation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,@PathVariable UUID reservation) {
        try {
            return service.ownCancellation(SchoolDirectory.subject(jwt),school,category,facility,reservation)
                .map(SchoolFacilities::ok).orElseGet(SchoolFacilities::unavailableCancellation);
        } catch (ResponseStatusException denied) {
            if (denied.getStatusCode().value()!=403 && denied.getStatusCode().value()!=404) throw denied;
            return unavailableCancellation();
        }
    }
    private static ResponseEntity<OwnFacilityCancellation> unavailableCancellation() {
        return ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build();
    }
    @PutMapping(BOOKINGS+"/{reservation}/cancellation")
    ResponseEntity<FacilityReceipt> cancel(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID facility,@PathVariable UUID reservation,@RequestBody FacilityInput body) {
        body.exact("expectedRevision");
        return ok(service.cancel(SchoolDirectory.subject(jwt),school,category,facility,reservation,body.revision()));
    }
    @GetMapping(BOOKINGS+"/{reservation}/reschedule-review")
    ResponseEntity<FacilityMoveReview> reviewMove(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String category,@PathVariable String facility,@PathVariable String reservation,
        @RequestParam MultiValueMap<String,String> query){
        if(!query.keySet().equals(Set.of("startsAt","endsAt")))throw SchoolFacilityService.invalid();
        return ok(service.reviewMove(FacilityMoveInput.actor(jwt),FacilityMoveInput.id(school),FacilityMoveInput.id(category),
            FacilityMoveInput.id(facility),FacilityMoveInput.id(reservation),FacilityInput.parseOffset(FacilityMoveInput.one(query,"startsAt")),
            FacilityInput.parseOffset(FacilityMoveInput.one(query,"endsAt"))));
    }
    @PostMapping(BOOKINGS+"/{reservation}/reschedule")
    ResponseEntity<FacilityMoveReceipt> move(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String category,@PathVariable String facility,@PathVariable String reservation,
        @RequestBody FacilityMoveInput body,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw SchoolFacilityService.invalid();
        var moved=service.move(FacilityMoveInput.actor(jwt),FacilityMoveInput.id(school),FacilityMoveInput.id(category),
            FacilityMoveInput.id(facility),FacilityMoveInput.id(reservation),body);
        return result(moved.created()?HttpStatus.CREATED:HttpStatus.OK,moved.receipt());
    }
    @GetMapping(BOOKINGS+"/{reservation}/reschedule-receipt")
    ResponseEntity<FacilityMoveReceipt> moveReceipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String category,@PathVariable String facility,@PathVariable String reservation,
        @RequestParam MultiValueMap<String,String> query){
        if(!query.keySet().equals(Set.of("startsAt","endsAt","timezone","expectedFingerprint")))throw SchoolFacilityService.invalid();
        var input=FacilityMoveInput.parse(FacilityMoveInput.one(query,"startsAt"),FacilityMoveInput.one(query,"endsAt"),
            FacilityMoveInput.one(query,"timezone"),FacilityMoveInput.one(query,"expectedFingerprint"));
        return ok(service.moveReceipt(FacilityMoveInput.actor(jwt),FacilityMoveInput.id(school),FacilityMoveInput.id(category),
            FacilityMoveInput.id(facility),FacilityMoveInput.id(reservation),input));
    }
    private static <T> ResponseEntity<T> ok(T data){return result(HttpStatus.OK,data);}
    private static <T> ResponseEntity<T> result(HttpStatus status,T data) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);
    }
}

record FacilityCapabilities(boolean canReadCatalogue,boolean canManageCatalogue,boolean canReadReservations,
    boolean canBook,boolean canManageReservations,LocalDate schoolToday,String timezone) {}
record FacilityCategory(UUID id,String code,String label,boolean enabled,long revision) {}
record PrivateFacility(UUID id,UUID categoryId,String code,String label,int capacity,String state,long revision) {}
record PrivateFacilityBooking(UUID id,String startsAt,String endsAt,String timezone,String state,long revision) {
    static PrivateFacilityBooking fromStored(UUID id,OffsetDateTime starts,OffsetDateTime ends,int startOffset,int endOffset,
        String timezone,String state,long revision) {
        // Format strings after applying each original offset, avoiding JSON/JDBC
        // normalisation and any dependency on the current edition of timezone rules.
        var format=DateTimeFormatter.ISO_OFFSET_DATE_TIME;
        return new PrivateFacilityBooking(id,format.format(starts.withOffsetSameInstant(ZoneOffset.ofTotalSeconds(startOffset))),
            format.format(ends.withOffsetSameInstant(ZoneOffset.ofTotalSeconds(endOffset))),timezone,state,revision);
    }
}
record FacilityReceipt(UUID id,long revision) {}
record OwnFacilityCancellation(UUID id,String state,long revision) {}
record OwnUpcomingFacilityReservations(UUID schoolId,UUID categoryId,UUID facilityId,LocalDate from,LocalDate to,
    String windowTimezone,List<PrivateFacilityBooking> reservations) {}
record FacilityBookResult(FacilityReceipt receipt,boolean created) {}
record StoredFacilityBooking(UUID id,OffsetDateTime startsAt,OffsetDateTime endsAt,String timezone,String state,long revision,
    boolean owned) {}
record FacilityBookingReplay(UUID id,OffsetDateTime startsAt,OffsetDateTime endsAt,int startsOffsetSeconds,int endsOffsetSeconds,
    boolean owned) {}

@JsonDeserialize(using=FacilityInput.Decoder.class)
record FacilityInput(Map<String,JsonNode> fields) {
    void exact(String... keys){if(!fields.keySet().equals(Set.of(keys)))throw SchoolFacilityService.invalid();}
    String string(String key) {
        var field=fields.get(key);
        if(field==null||!field.isTextual())throw SchoolFacilityService.invalid();
        return field.textValue();
    }
    String text(String key) {
        var value=string(key);
        if(value.isBlank()||value.length()>120||value.codePoints().anyMatch(Character::isISOControl))throw SchoolFacilityService.invalid();
        return value.strip();
    }
    String code(String key,boolean category) {
        var value=string(key);
        if(value.length()>(category?32:40))throw SchoolFacilityService.invalid();
        value=value.strip();
        if(!value.matches(category?"[A-Za-z0-9][A-Za-z0-9_-]{0,31}":"[A-Za-z0-9][A-Za-z0-9._-]{0,39}"))
            throw SchoolFacilityService.invalid();
        return value.toUpperCase(Locale.ROOT);
    }
    boolean bool(String key) {
        var field=fields.get(key);
        if(field==null||!field.isBoolean())throw SchoolFacilityService.invalid();
        return field.booleanValue();
    }
    long integer(String key,long min,long max) {
        var field=fields.get(key);
        if(field==null||!field.isIntegralNumber()||!field.canConvertToLong())throw SchoolFacilityService.invalid();
        long value=field.longValue();
        if(value<min||value>max)throw SchoolFacilityService.invalid();
        return value;
    }
    int capacity(){return (int)integer("capacity",1,10000);}
    long revision(){return integer("expectedRevision",0,9_007_199_254_740_990L);}
    String state(){
        String value=string("state");
        if(!Set.of("AVAILABLE","UNAVAILABLE","RETIRED").contains(value))throw SchoolFacilityService.invalid();
        return value;
    }
    OffsetDateTime offset(String key) {return parseOffset(string(key));}
    static OffsetDateTime parseOffset(String value) {
        if(!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:00(?:Z|[+-][0-9]{2}:[0-9]{2})"))
            throw SchoolFacilityService.invalid();
        try{return OffsetDateTime.parse(value);}
        catch(DateTimeException malformed){throw SchoolFacilityService.invalid();}
    }
    UUID operation(){
        var value=string("operationId");
        if(!value.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))throw SchoolFacilityService.invalid();
        return UUID.fromString(value);
    }
    static class Decoder extends JsonDeserializer<FacilityInput> {
        @Override public FacilityInput deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.isExpectedStartObjectToken())return invalid(context);
            Map<String,JsonNode> data=new HashMap<>();
            while(parser.nextToken()==JsonToken.FIELD_NAME) {
                String key=parser.currentName();
                var value=parser.nextToken();
                if(data.size()>=3||data.containsKey(key)||value==null||!value.isScalarValue())return invalid(context);
                data.put(key,parser.readValueAsTree());
            }
            // FacilityInput is a standalone request body; there must be no second JSON value.
            if(parser.currentToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null)return invalid(context);
            return new FacilityInput(Map.copyOf(data));
        }
        private static FacilityInput invalid(DeserializationContext context)throws IOException {
            return context.reportInputMismatch(FacilityInput.class,"Expected only exact facility input fields");
        }
    }
}

@Service
class SchoolFacilityService {
    private static final String CAT_READ="facilities.catalog.read", CAT_MANAGE="facilities.catalog.manage",
        SCHEDULE="facilities.reservations.read", BOOK="facilities.reservations.book", MANAGE="facilities.reservations.manage";
    private static final int OWN_WINDOW_LIMIT=100;
    private static final String CATS=" from school_facility_category where school_id=:school";
    private static final String ROOMS=" from school_facility where school_id=:school and category_id=:category";
    private static final String BOOKINGS=" from school_facility_reservation where school_id=:school and category_id=:category and facility_id=:facility";
    private static final String CATEGORY_FIELDS="id,code,label,enabled,revision", ROOM_FIELDS="id,category_id,code,label,capacity,state,revision",
        BOOKING_FIELDS="id,starts_at,ends_at,timezone,state,revision", RECEIPT="id,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolFacilityService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    FacilityCapabilities capabilities(String actor,UUID school) {
        scope(school);
        boolean cat=schools.hasPermission(actor,school,CAT_READ),configure=schools.hasPermission(actor,school,CAT_MANAGE),
            schedule=schools.hasPermission(actor,school,SCHEDULE),book=schools.hasPermission(actor,school,BOOK),
            manage=schools.hasPermission(actor,school,MANAGE);
        if(!cat&&!configure&&!schedule&&!book&&!manage)throw forbidden();
        var zone=zone(school,false);
        return new FacilityCapabilities(cat,configure,schedule,book,manage,now().atZoneSameInstant(zone).toLocalDate(),zone.getId());
    }
    @Transactional
    List<FacilityCategory> categories(String actor,UUID school,int limit,UUID after) {
        access(actor,school,CAT_READ);
        return page(tenant(db.sql("select "+CATEGORY_FIELDS+CATS+page(after)),school),after,limit)
            .query(FacilityCategory.class).list();
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityReceipt createCategory(String actor,UUID school,String code,String label) {
        catalogueWriteAccess(actor,school);
        var id=UUID.randomUUID();
        var inserted=tenant(db.sql("""
            insert into school_facility_category(school_id,id,code,label) values(:school,:id,:code,:label)
            on conflict do nothing returning id,revision
            """),school).param("id",id).param("code",code).param("label",label).query(FacilityReceipt.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        var saved=inserted.orElseThrow(SchoolFacilityService::conflict);
        audit(actor,school,saved.id(),null,"facility.category.created");
        return verifyCatalogueCategory(actor,school,saved,new FacilityCategory(id,code,label,true,0));
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityReceipt editCategory(String actor,UUID school,UUID category,String label,boolean enabled,long expected) {
        catalogueWriteAccess(actor,school);
        var old=catalogueCategory(actor,school,category," for update");
        if(old.revision()!=expected)throw conflict();
        if(old.label().equals(label)&&old.enabled()==enabled)return new FacilityReceipt(old.id(),expected);
        var updated=categoryQ(db.sql("""
            update school_facility_category set label=:label,enabled=:enabled,revision=revision+1
            where school_id=:school and id=:category returning id,revision
            """),school,category).param("label",label).param("enabled",enabled).query(FacilityReceipt.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        var saved=updated.orElseThrow(SchoolFacilityService::conflict);
        audit(actor,school,category,null,"facility.category.edited");
        return verifyCatalogueCategory(actor,school,saved,new FacilityCategory(category,old.code(),label,enabled,expected+1));
    }
    @Transactional
    List<PrivateFacility> facilities(String actor,UUID school,UUID category,int limit,UUID after) {
        access(actor,school,CAT_READ);
        category(school,category,"");
        return page(categoryQ(db.sql("select "+ROOM_FIELDS+ROOMS+page(after)),school,category),after,limit)
            .query(PrivateFacility.class).list();
    }
    @Transactional
    PrivateFacility facility(String actor,UUID school,UUID category,UUID facility) {
        access(actor,school,CAT_READ);
        return room(school,category,facility,"");
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityReceipt createFacility(String actor,UUID school,UUID category,String code,String label,int capacity) {
        catalogueWriteAccess(actor,school);
        var parent=catalogueCategory(actor,school,category," for share");
        if(!parent.enabled())throw notFound();
        var id=UUID.randomUUID();
        var inserted=roomQ(db.sql("""
            insert into school_facility(school_id,category_id,id,code,label,capacity)
            values(:school,:category,:facility,:code,:label,:capacity) on conflict do nothing returning id,revision
            """),school,category,id).param("code",code).param("label",label).param("capacity",capacity)
            .query(FacilityReceipt.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        var saved=inserted.orElseThrow(SchoolFacilityService::conflict);
        audit(actor,school,saved.id(),category,"facility.registered");
        return verifyCatalogueFacility(actor,school,saved,new PrivateFacility(id,category,code,label,capacity,"AVAILABLE",0));
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityReceipt editFacility(String actor,UUID school,UUID category,UUID facility,String label,int capacity,long expected) {
        catalogueWriteAccess(actor,school);
        var old=catalogueFacility(actor,school,category,facility," for update");
        if(old.revision()!=expected||old.state().equals("RETIRED"))throw conflict();
        if(old.label().equals(label)&&old.capacity()==capacity)return new FacilityReceipt(facility,expected);
        var updated=roomQ(db.sql("""
            update school_facility set label=:label,capacity=:capacity,revision=revision+1
            where school_id=:school and category_id=:category and id=:facility returning id,revision
            """),school,category,facility).param("label",label).param("capacity",capacity).query(FacilityReceipt.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        var saved=updated.orElseThrow(SchoolFacilityService::conflict);
        audit(actor,school,facility,category,"facility.edited");
        return verifyCatalogueFacility(actor,school,saved,
            new PrivateFacility(facility,category,old.code(),label,capacity,old.state(),expected+1));
    }
    private void catalogueWriteAccess(String actor,UUID school){
        // Reject an initially unauthorized request before it can wait on the
        // existing module lock, then reprove after the lock is acquired.
        schools.scope(school);
        schools.require(actor,school,CAT_MANAGE);
        SchoolModuleService.lock(db,school,"facilities",true);
        schools.require(actor,school,CAT_MANAGE);
    }
    // Current catalogue authority is not stabilized by row or module locks.
    // Reprove on either exact point hit/absence and after the audit/readback.
    private FacilityCategory catalogueCategory(String actor,UUID school,UUID category,String lock){
        var row=categoryQ(db.sql("select "+CATEGORY_FIELDS+CATS+" and id=:category"+lock),school,category)
            .query(FacilityCategory.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        return row.orElseThrow(SchoolFacilityService::notFound);
    }
    private PrivateFacility catalogueFacility(String actor,UUID school,UUID category,UUID facility,String lock){
        var row=roomQ(db.sql("select "+ROOM_FIELDS+ROOMS+" and id=:facility"+lock),school,category,facility)
            .query(PrivateFacility.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        return row.orElseThrow(SchoolFacilityService::notFound);
    }
    private FacilityReceipt verifyCatalogueCategory(String actor,UUID school,FacilityReceipt saved,FacilityCategory expected){
        schools.require(actor,school,CAT_MANAGE);
        var current=catalogueCategory(actor,school,expected.id(),"");
        if(!current.equals(expected)||!saved.equals(new FacilityReceipt(current.id(),current.revision())))throw conflict();
        return saved;
    }
    private FacilityReceipt verifyCatalogueFacility(String actor,UUID school,FacilityReceipt saved,PrivateFacility expected){
        schools.require(actor,school,CAT_MANAGE);
        var current=catalogueFacility(actor,school,expected.categoryId(),expected.id(),"");
        if(!current.equals(expected)||!saved.equals(new FacilityReceipt(current.id(),current.revision())))throw conflict();
        return saved;
    }
    @Transactional
    FacilityReceipt state(String actor,UUID school,UUID category,UUID facility,String target,long expected) {
        access(actor,school,CAT_MANAGE);
        var old=room(school,category,facility," for update");
        schools.require(actor,school,CAT_MANAGE);
        if(old.revision()!=expected||old.state().equals("RETIRED"))throw conflict();
        if(old.state().equals(target))return new FacilityReceipt(facility,expected);
        if(old.state().equals("AVAILABLE")&&!target.equals("UNAVAILABLE"))throw conflict();
        if(!target.equals("AVAILABLE")&&roomQ(db.sql("select exists(select 1"+BOOKINGS+
            " and state='BOOKED' and starts_at>cast(:now as timestamptz)-interval '8 hours' and ends_at>:now)"),school,category,facility).param("now",now()).query(Boolean.class).single())
            throw conflict();
        var saved=roomQ(db.sql("""
            update school_facility set state=:state,revision=revision+1
            where school_id=:school and category_id=:category and id=:facility returning id,revision
            """),school,category,facility).param("state",target).query(FacilityReceipt.class).single();
        audit(actor,school,facility,category,"facility.state_changed");
        return saved;
    }
    @Transactional
    List<PrivateFacilityBooking> schedule(String actor,UUID school,UUID category,UUID facility,LocalDate from,LocalDate to,int limit,UUID after) {
        access(actor,school,SCHEDULE);
        var zone=zone(school,true);
        room(school,category,facility," for share");
        schools.require(actor,school,SCHEDULE);
        var today=now().atZoneSameInstant(zone).toLocalDate();
        if(from.isBefore(today.minusDays(30))||to.isAfter(today.plusDays(90))||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)
            throw invalid();
        // Official local-day start may differ from midnight during offset gaps; booking
        // intervals themselves must have explicitly valid offsets.
        var start=from.atStartOfDay(zone).toOffsetDateTime();
        var end=to.plusDays(1).atStartOfDay(zone).toOffsetDateTime();
        return page(roomQ(db.sql("select "+BOOKING_FIELDS+",starts_offset_seconds,ends_offset_seconds"+
            BOOKINGS+" and starts_at>cast(:start as timestamptz)-interval '8 hours' and starts_at<:end and ends_at>:start"+page(after)),
            school,category,facility).param("start",start).param("end",end),after,limit)
            .query((rs,row)->PrivateFacilityBooking.fromStored(rs.getObject("id",UUID.class),
                rs.getObject("starts_at",OffsetDateTime.class),rs.getObject("ends_at",OffsetDateTime.class),
                rs.getInt("starts_offset_seconds"),rs.getInt("ends_offset_seconds"),
                rs.getString("timezone"),rs.getString("state"),rs.getLong("revision"))).list();
    }
    @Transactional
    FacilityBookResult book(String actor,UUID school,UUID category,UUID facility,OffsetDateTime start,OffsetDateTime end,UUID operation) {
        access(actor,school,BOOK);
        var zone=zone(school,true);
        var place=room(school,category,facility," for update");
        schools.require(actor,school,BOOK);
        var prior=roomQ(db.sql("select id,starts_at,ends_at,starts_offset_seconds,ends_offset_seconds,(owner_subject=:actor) owned"+
            BOOKINGS+" and operation_id=:operation"),school,category,facility)
            .param("actor",actor).param("operation",operation).query(FacilityBookingReplay.class).optional();
        if(prior.isPresent()) {
            var old=prior.get();
            // Compare original offered offsets, independent of later school settings or tzdata changes.
            if(!old.owned()||!old.startsAt().isEqual(start)||!old.endsAt().isEqual(end)
                ||old.startsOffsetSeconds()!=start.getOffset().getTotalSeconds()
                ||old.endsOffsetSeconds()!=end.getOffset().getTotalSeconds())throw conflict();
            return new FacilityBookResult(new FacilityReceipt(old.id(),0),false);
        }
        if(!place.state().equals("AVAILABLE"))throw conflict();
        var observed=now();
        var today=observed.atZoneSameInstant(zone).toLocalDate();
        validateTime(start,end,zone,today);
        if(!start.isAfter(observed))throw conflict();
        boolean overlap=roomQ(db.sql("select exists(select 1"+BOOKINGS+
            " and state='BOOKED' and starts_at>cast(:start as timestamptz)-interval '8 hours' and starts_at<:end and ends_at>:start)"),school,category,facility)
            .param("start",start).param("end",end).query(Boolean.class).single();
        if(overlap)throw conflict();
        return new FacilityBookResult(createBookingRow(actor,school,category,facility,UUID.randomUUID(),operation,start,end,zone),true);
    }
    @Transactional
    FacilityReceipt cancel(String actor,UUID school,UUID category,UUID facility,UUID reservation,long expected) {
        scope(school);
        if(!schools.hasPermission(actor,school,BOOK)&&!schools.hasPermission(actor,school,MANAGE))throw forbidden();
        room(school,category,facility," for update");
        boolean scheduler=schools.hasPermission(actor,school,MANAGE);
        boolean booker=schools.hasPermission(actor,school,BOOK);
        if(!scheduler&&!booker)throw forbidden();
        var target=roomQ(db.sql("select "+BOOKING_FIELDS+",(owner_subject=:actor) owned"+BOOKINGS+
            " and id=:reservation and (:scheduler or owner_subject=:actor) for update"),school,category,facility)
            .param("reservation",reservation).param("actor",actor).param("scheduler",scheduler)
            .query(StoredFacilityBooking.class).optional().orElseThrow(SchoolFacilityService::notFound);
        if(!schools.hasPermission(actor,school,MANAGE)&&!(target.owned()&&schools.hasPermission(actor,school,BOOK)))throw forbidden();
        if(target.revision()!=expected||!target.state().equals("BOOKED")||!target.startsAt().isAfter(now()))throw conflict();
        return cancelBookingRow(actor,school,category,facility,reservation);
    }
    private FacilityReceipt createBookingRow(String actor,UUID school,UUID category,UUID facility,UUID reservation,
        UUID operation,OffsetDateTime start,OffsetDateTime end,ZoneId zone){
        var saved=roomQ(db.sql("""
            insert into school_facility_reservation(school_id,category_id,facility_id,id,owner_subject,operation_id,starts_at,ends_at,
                timezone,starts_offset_seconds,ends_offset_seconds)
            values(:school,:category,:facility,:reservation,:actor,:operation,:start,:end,:zone,:startOffset,:endOffset)
            returning id,revision
            """),school,category,facility).param("reservation",reservation).param("actor",actor).param("operation",operation)
            .param("start",start).param("end",end).param("zone",zone.getId())
            .param("startOffset",start.getOffset().getTotalSeconds()).param("endOffset",end.getOffset().getTotalSeconds())
            .query(FacilityReceipt.class).single();
        audit(actor,school,saved.id(),facility,"facility.reservation.booked");
        return saved;
    }
    private FacilityReceipt cancelBookingRow(String actor,UUID school,UUID category,UUID facility,UUID reservation){
        var saved=roomQ(db.sql("""
            update school_facility_reservation set state='CANCELLED',revision=revision+1
            where school_id=:school and category_id=:category and facility_id=:facility and id=:reservation returning id,revision
            """),school,category,facility).param("reservation",reservation).query(FacilityReceipt.class).single();
        audit(actor,school,saved.id(),facility,"facility.reservation.cancelled");
        return saved;
    }

    private static final String MOVE_ACTION="facility.reservation.rescheduled";
    private static final String MOVE_FIELDS="id,operation_id,starts_at,ends_at,timezone,state,revision,starts_offset_seconds,ends_offset_seconds";
    private record MoveReservation(UUID id,UUID operationId,OffsetDateTime starts,OffsetDateTime ends,String timezone,String state,long revision,
        int startOffset,int endOffset,boolean owned){
        FacilityMoveInterval interval(){
            var stored=PrivateFacilityBooking.fromStored(id,starts,ends,startOffset,endOffset,timezone,state,revision);
            return new FacilityMoveInterval(stored.startsAt(),stored.endsAt(),stored.timezone());
        }
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityMoveReview reviewMove(String actor,UUID school,UUID category,UUID facility,UUID original,OffsetDateTime start,OffsetDateTime end){
        access(actor,school,BOOK);
        var zone=zone(school,true);
        var place=room(school,category,facility," for share");
        schools.require(actor,school,BOOK);
        var source=ownMoveSource(actor,school,category,facility,original);
        var target=moveInterval(start,end,zone.getId());
        requireNewMove(school,category,facility,place,source,start,end,zone);
        schools.require(actor,school,BOOK);
        return new FacilityMoveReview(original,0,source.interval(),target,moveFingerprint(actor,school,category,facility,source,target));
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityMoveResult move(String actor,UUID school,UUID category,UUID facility,UUID original,FacilityMoveInput input){
        access(actor,school,BOOK);
        var zone=zone(school,true); // same module -> school -> room as native booking
        var place=room(school,category,facility," for update");
        schools.require(actor,school,BOOK);
        var source=ownMoveSource(actor,school,category,facility,original);
        var target=moveInterval(input.startsAt(),input.endsAt(),input.timezone());
        String fingerprint=moveFingerprint(actor,school,category,facility,source,target);
        if(!fingerprint.equals(input.expectedFingerprint()))throw conflict();
        var recorded=recordedMove(actor,school,category,facility,source,target,fingerprint);
        if(recorded.isPresent()){
            schools.require(actor,school,BOOK);
            return new FacilityMoveResult(false,recorded.get());
        }
        if(!zone.getId().equals(input.timezone()))throw conflict();
        requireNewMove(school,category,facility,place,source,input.startsAt(),input.endsAt(),zone);
        UUID destination=moveId("eduverse-facility-move-reservation-v1:",fingerprint);
        UUID operation=moveId("eduverse-facility-move-operation-v1:",fingerprint);
        cancelBookingRow(actor,school,category,facility,original);
        try{
            createBookingRow(actor,school,category,facility,destination,operation,input.startsAt(),input.endsAt(),zone);
            auditMove(actor,school,original,destination,fingerprint);
        }catch(org.springframework.dao.DuplicateKeyException collision){throw conflict();}
        var changed=ownMoveSource(actor,school,category,facility,original);
        var receipt=recordedMove(actor,school,category,facility,changed,target,fingerprint).orElseThrow(SchoolFacilityService::conflict);
        // Current BOOK authority is not stabilized by a room lock. Native
        // cancellation/booking and linkage audit must all roll back if it or
        // the reviewed future interval expires during any late FK/audit wait.
        schools.require(actor,school,BOOK);
        var observed=now();
        if(!source.starts().isAfter(observed)||!input.startsAt().isAfter(observed)||receipt.destinationCancelled())throw conflict();
        validateTime(input.startsAt(),input.endsAt(),zone,observed.atZoneSameInstant(zone).toLocalDate());
        return new FacilityMoveResult(true,receipt);
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    FacilityMoveReceipt moveReceipt(String actor,UUID school,UUID category,UUID facility,UUID original,FacilityMoveInput input){
        access(actor,school,BOOK);
        room(school,category,facility," for share");
        schools.require(actor,school,BOOK);
        var source=ownMoveSource(actor,school,category,facility,original);
        var target=moveInterval(input.startsAt(),input.endsAt(),input.timezone());
        String fingerprint=moveFingerprint(actor,school,category,facility,source,target);
        if(!fingerprint.equals(input.expectedFingerprint()))throw conflict();
        var receipt=recordedMove(actor,school,category,facility,source,target,fingerprint).orElseThrow(SchoolFacilityService::notFound);
        schools.require(actor,school,BOOK);
        return receipt;
    }
    private MoveReservation ownMoveSource(String actor,UUID school,UUID category,UUID facility,UUID original){
        return roomQ(db.sql("select "+MOVE_FIELDS+",true as owned"+BOOKINGS+" and id=:reservation and owner_subject=:actor"),
            school,category,facility).param("reservation",original).param("actor",actor)
            .query((rs,n)->moveRow(rs)).optional().orElseThrow(SchoolFacilityService::notFound);
    }
    private static MoveReservation moveRow(java.sql.ResultSet rs)throws java.sql.SQLException{
        return new MoveReservation(rs.getObject("id",UUID.class),rs.getObject("operation_id",UUID.class),
            rs.getObject("starts_at",OffsetDateTime.class),rs.getObject("ends_at",OffsetDateTime.class),rs.getString("timezone"),
            rs.getString("state"),rs.getLong("revision"),rs.getInt("starts_offset_seconds"),rs.getInt("ends_offset_seconds"),rs.getBoolean("owned"));
    }
    private void requireNewMove(UUID school,UUID category,UUID facility,PrivateFacility place,MoveReservation source,
        OffsetDateTime start,OffsetDateTime end,ZoneId zone){
        var observed=now();
        if(!place.state().equals("AVAILABLE")||!source.state().equals("BOOKED")||source.revision()!=0||
            !source.starts().isAfter(observed)||!start.isAfter(observed))throw conflict();
        validateTime(start,end,zone,observed.atZoneSameInstant(zone).toLocalDate());
        if(source.starts().isEqual(start)&&source.ends().isEqual(end))throw conflict();
        if(roomQ(db.sql("select exists(select 1"+BOOKINGS+
            " and state='BOOKED' and id<>:source and starts_at>cast(:start as timestamptz)-interval '8 hours' and starts_at<:end and ends_at>:start)"),school,category,facility)
            .param("source",source.id()).param("start",start).param("end",end).query(Boolean.class).single())throw conflict();
    }
    private java.util.Optional<FacilityMoveReceipt> recordedMove(String actor,UUID school,UUID category,UUID facility,
        MoveReservation source,FacilityMoveInterval target,String fingerprint){
        UUID destination=moveId("eduverse-facility-move-reservation-v1:",fingerprint);
        UUID operation=moveId("eduverse-facility-move-operation-v1:",fingerprint);
        UUID marker=moveId("eduverse-facility-move-audit-v1:",fingerprint);
        var rows=roomQ(db.sql("select "+MOVE_FIELDS+",(owner_subject=:actor) owned"+BOOKINGS+
            " and (id=:destination or operation_id=:operation)"),school,category,facility)
            .param("actor",actor).param("destination",destination).param("operation",operation).query((rs,n)->moveRow(rs)).list();
        // V43 grants only redacted audit ID/school/action, not resource/actor.
        // A caller may choose any legacy operation UUID, so require the
        // independently deterministic destination ID AND linkage audit too.
        var event=db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",marker).query(String.class).optional();
        if(rows.isEmpty()&&event.isEmpty())return java.util.Optional.empty();
        if(rows.size()!=1||event.isEmpty()||!MOVE_ACTION.equals(event.get())||
            !source.state().equals("CANCELLED")||source.revision()!=1)throw conflict();
        var row=rows.getFirst();
        if(!row.owned()||!row.id().equals(destination)||!row.operationId().equals(operation)||!row.interval().equals(target))throw conflict();
        return java.util.Optional.of(new FacilityMoveReceipt(source.id(),destination,source.interval(),target,row.state().equals("CANCELLED")));
    }
    private void auditMove(String actor,UUID school,UUID source,UUID destination,String fingerprint){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:id,:school,:actor,:action,:destination,:source,clock_timestamp())
            """).param("id",moveId("eduverse-facility-move-audit-v1:",fingerprint)).param("school",school).param("actor",actor)
            .param("action",MOVE_ACTION).param("destination",destination).param("source",source).update();
    }
    private static FacilityMoveInterval moveInterval(OffsetDateTime start,OffsetDateTime end,String zone){
        var format=DateTimeFormatter.ISO_OFFSET_DATE_TIME;
        return new FacilityMoveInterval(format.format(start),format.format(end),zone);
    }
    private static String moveFingerprint(String actor,UUID school,UUID category,UUID facility,MoveReservation source,FacilityMoveInterval target){
        try(var bytes=new ByteArrayOutputStream();var out=new DataOutputStream(bytes)){
            out.writeUTF("eduverse-facility-own-reschedule-v1");out.writeUTF(actor);out.writeUTF(school.toString());
            out.writeUTF(category.toString());out.writeUTF(facility.toString());out.writeUTF(source.id().toString());
            out.writeUTF(source.operationId().toString());out.writeLong(0);
            for(var interval:List.of(source.interval(),target)){
                out.writeUTF(interval.startsAt());out.writeUTF(interval.endsAt());out.writeUTF(interval.timezone());
            }
            out.flush();return HexFormat.of().formatHex(moveHash(bytes.toByteArray()));
        }catch(IOException impossible){throw new IllegalStateException(impossible);}
    }
    private static UUID moveId(String namespace,String fingerprint){
        byte[] digest=moveHash((namespace+fingerprint).getBytes(StandardCharsets.US_ASCII));
        digest[6]=(byte)((digest[6]&15)|128);digest[8]=(byte)((digest[8]&63)|128);
        var b=ByteBuffer.wrap(digest);return new UUID(b.getLong(),b.getLong());
    }
    private static byte[] moveHash(byte[] input){
        try{return MessageDigest.getInstance("SHA-256").digest(input);}
        catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }

    @Transactional
    OwnUpcomingFacilityReservations ownUpcoming(String actor,UUID school,UUID category,UUID facility,LocalDate from,LocalDate to) {
        access(actor,school,BOOK);
        var zone=zone(school,true);
        room(school,category,facility," for share");
        schools.require(actor,school,BOOK);
        // The request is scoped by current school-local days; booking clocks retain their stored offsets.
        var observed=now();
        var today=observed.atZoneSameInstant(zone).toLocalDate();
        if(from.isBefore(today)||to.isAfter(today.plusDays(90))||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)
            throw invalid();
        var start=from.atStartOfDay(zone).toOffsetDateTime();
        var end=to.plusDays(1).atStartOfDay(zone).toOffsetDateTime();
        var rows=roomQ(db.sql("select "+BOOKING_FIELDS+",starts_offset_seconds,ends_offset_seconds"+BOOKINGS+
            " and owner_subject=:actor and state='BOOKED' and starts_at>:observed"+
            " and starts_at>=:start and starts_at<:end order by starts_at,id limit :probe"),school,category,facility)
            .param("actor",actor).param("observed",observed).param("start",start).param("end",end)
            .param("probe",OWN_WINDOW_LIMIT+1)
            .query((rs,row)->PrivateFacilityBooking.fromStored(rs.getObject("id",UUID.class),
                rs.getObject("starts_at",OffsetDateTime.class),rs.getObject("ends_at",OffsetDateTime.class),
                rs.getInt("starts_offset_seconds"),rs.getInt("ends_offset_seconds"),
                rs.getString("timezone"),rs.getString("state"),rs.getLong("revision"))).list();
        schools.require(actor,school,BOOK);
        // Refuse to return any rows instead of pretending a truncated list is complete.
        if(rows.size()>OWN_WINDOW_LIMIT)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        return new OwnUpcomingFacilityReservations(school,category,facility,from,to,zone.getId(),rows);
    }
    @Transactional
    java.util.Optional<OwnFacilityCancellation> ownCancellation(String actor,UUID school,UUID category,UUID facility,UUID reservation) {
        access(actor,school,BOOK);
        var recorded=roomQ(db.sql("select id,state,revision"+BOOKINGS+
            " and id=:reservation and owner_subject=:actor and state='CANCELLED' and revision=1"),school,category,facility)
            .param("reservation",reservation).param("actor",actor).query(OwnFacilityCancellation.class).optional();
        schools.require(actor,school,BOOK);
        return recorded;
    }
    static void validateTime(OffsetDateTime start,OffsetDateTime end,ZoneId zone,LocalDate today) {
        var startDay=start.toLocalDate();
        var endDay=end.toLocalDate();
        if(!zone.getRules().isValidOffset(start.toLocalDateTime(),start.getOffset())||
            !zone.getRules().isValidOffset(end.toLocalDateTime(),end.getOffset())||
            startDay.isBefore(today)||startDay.isAfter(today.plusDays(90))||
            !(endDay.equals(startDay)||(endDay.equals(startDay.plusDays(1))&&end.toLocalTime().equals(LocalTime.MIDNIGHT))))throw invalid();
        var elapsed=Duration.between(start,end);
        if(elapsed.compareTo(Duration.ofMinutes(15))<0||elapsed.compareTo(Duration.ofHours(8))>0)throw invalid();
    }
    private FacilityCategory category(UUID school,UUID category,String lock) {
        return categoryQ(db.sql("select "+CATEGORY_FIELDS+CATS+" and id=:category"+lock),school,category).query(FacilityCategory.class)
            .optional().orElseThrow(SchoolFacilityService::notFound);
    }
    private PrivateFacility room(UUID school,UUID category,UUID facility,String lock) {
        return roomQ(db.sql("select "+ROOM_FIELDS+ROOMS+" and id=:facility"+lock),school,category,facility).query(PrivateFacility.class)
            .optional().orElseThrow(SchoolFacilityService::notFound);
    }
    private ZoneId zone(UUID school,boolean lock) {
        // Branding takes the school row only. Scheduling takes module -> school
        // -> room; overlap/status/cancel never request the school row after a room.
        return ZoneId.of(tenant(db.sql("select timezone from school where id=:school and active"+(lock?" for share":"")),school)
            .query(String.class).optional().orElseThrow(SchoolFacilityService::forbidden));
    }
    private OffsetDateTime now(){return db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();}
    private static String page(UUID after){return (after==null?"":" and id>:after")+" order by id limit :limit";}
    private static JdbcClient.StatementSpec page(JdbcClient.StatementSpec statement,UUID after,int limit) {
        if(after!=null)statement.param("after",after);
        return statement.param("limit",limit);
    }
    private void access(String actor,UUID school,String permission){scope(school);schools.require(actor,school,permission);}
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,"facilities",true);}
    private static JdbcClient.StatementSpec tenant(JdbcClient.StatementSpec statement,UUID school){return statement.param("school",school);}
    private static JdbcClient.StatementSpec categoryQ(JdbcClient.StatementSpec statement,UUID school,UUID category) {
        return tenant(statement,school).param("category",category);
    }
    private static JdbcClient.StatementSpec roomQ(JdbcClient.StatementSpec statement,UUID school,UUID category,UUID room) {
        return categoryQ(statement,school,category).param("facility",room);
    }
    private void audit(String actor,UUID school,UUID resource,UUID parent,String action) {
        tenant(db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,:parent,clock_timestamp())
            """),school).param("id",UUID.randomUUID()).param("actor",actor).param("action",action).param("resource",resource)
            .param("parent",parent).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
