package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.core.StreamReadFeature;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.Set;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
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
class SchoolLibrary {
    private final SchoolLibraryService library;
    SchoolLibrary(SchoolLibraryService library) { this.library=library; }

    @GetMapping("/library/books")
    ResponseEntity<List<StaffLibraryBook>> inventory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) @Size(max=80) String search,@RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after,
        @RequestParam(required=false) @Pattern(regexp="DRAFT|PUBLISHED|ARCHIVED") String state) {
        return ok(library.inventory(SchoolDirectory.subject(jwt),school,search,limit,after,state));
    }

    @GetMapping("/library/inventory-summary")
    ResponseEntity<LibraryInventorySummary> inventorySummary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(library.inventorySummary(SchoolDirectory.subject(jwt),school));
    }

    @PostMapping("/library/books")
    ResponseEntity<StaffLibraryBook> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewLibraryBook input) {
        return created(library.create(SchoolDirectory.subject(jwt),school,input));
    }

    @GetMapping("/library/books/{book}")
    ResponseEntity<StaffLibraryBook> staffBook(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book) {
        return ok(library.staffBook(SchoolDirectory.subject(jwt),school,book));
    }

    @PutMapping("/library/books/{book}/state")
    ResponseEntity<StaffLibraryBook> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @Valid @RequestBody LibraryBookState input) {
        return ok(library.change(SchoolDirectory.subject(jwt),school,book,input));
    }

    @GetMapping("/library/books/{book}/draft-replacement-review")
    ResponseEntity<LibraryDraftReplacementReview> reviewDraftReplacement(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID book,HttpServletRequest request){
        LibraryDraftReplacementInput.noQuery(request);
        if(request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)throw LibraryDraftReplacementInput.invalid();
        return ok(library.reviewDraftReplacement(SchoolDirectory.subject(jwt),school,book));
    }

    @PostMapping(value="/library/books/{book}/reviewed-draft-replacement",consumes="application/json")
    ResponseEntity<LibraryDraftReplacementReceipt> replaceDraft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID book,HttpServletRequest request){
        LibraryDraftReplacementInput.noQuery(request);
        return created(library.replaceDraft(SchoolDirectory.subject(jwt),school,book,LibraryDraftReplacementInput.read(request)));
    }

    @GetMapping("/library/books/{book}/copies")
    ResponseEntity<List<LibraryCopy>> copies(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(library.copies(SchoolDirectory.subject(jwt),school,book,limit,after));
    }

    // Read-only POST: the staff-only accession stays out of URL/query logs.
    @PostMapping("/library/books/{book}/copies/lookup")
    ResponseEntity<LibraryAccessionRecord> lookupCopy(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID book,@Valid @RequestBody LookupLibraryCopy input) {
        return ok(library.byAccession(SchoolDirectory.subject(jwt),school,book,input.accessionCode()));
    }

    @PostMapping("/library/books/{book}/copies")
    ResponseEntity<LibraryCopy> copy(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,
        @Valid @RequestBody AddLibraryCopy input) {
        return created(library.addCopy(SchoolDirectory.subject(jwt),school,book,input));
    }

    @PutMapping("/library/books/{book}/copies/{copy}/retire")
    ResponseEntity<LibraryCopy> retire(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID book,@PathVariable UUID copy,
        @Valid @RequestBody RetireLibraryCopy input) {
        return ok(library.retire(SchoolDirectory.subject(jwt),school,book,copy,input));
    }

    @GetMapping("/my-library/capability")
    ResponseEntity<LibraryCatalogAvailable> catalogAvailable(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(library.catalogAvailable(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping("/my-library")
    ResponseEntity<List<MemberLibraryBook>> catalog(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) @Size(max=80) String search,@RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(library.catalog(SchoolDirectory.subject(jwt),school,search,limit,after));
    }

    private static <T> ResponseEntity<T> ok(T body) { return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body); }
    private static <T> ResponseEntity<T> created(T body) { return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(body); }
}
record StaffLibraryBook(UUID id,String title,String author,String isbn,String state,long revision,long activeCopies,long availableCopies) {}
record LibraryInventorySummary(long draftTitles,long publishedTitles,long archivedTitles,long activeCopies,long retiredCopies) {}
record LibraryCatalogAvailable(boolean enabled) {}
record MemberLibraryBook(UUID cursor,String title,String author,String isbn,long activeCopies,long availableCopies) {}
record LibraryCopy(UUID id,String accessionCode,String status,long revision) {}
record NewLibraryBook(@NotBlank @Size(max=180) String title,@Size(max=160) String author,@Size(max=24) String isbn) {}
record LibraryBookState(@NotBlank @Pattern(regexp="DRAFT|PUBLISHED|ARCHIVED") String state,
                        @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record LibraryAccessionRecord(UUID bookId,String accessionCode,String status,long revision) {}
record LookupLibraryCopy(@NotBlank @Pattern(regexp="^[A-Z0-9][A-Z0-9.-]{0,39}$") String accessionCode) {}
record AddLibraryCopy(@NotBlank @Size(max=40) String accessionCode) {}
record RetireLibraryCopy(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@JsonInclude(JsonInclude.Include.ALWAYS)
record LibraryDraftTitle(String title,String author,String isbn){}
record LibraryDraftReplacementReview(UUID schoolId,UUID originalId,long revision,LibraryDraftTitle original){}
record LibraryDraftReplacementReceipt(UUID schoolId,UUID originalId,long originalRevision,UUID replacementId,long replacementRevision,
    LibraryDraftTitle original,LibraryDraftTitle replacement){}
record LibraryDraftReplacementInput(LibraryDraftTitle expected,LibraryDraftTitle target){
    private static final int MAX_BYTES=8192;
    private static final Set<String> FIELDS=Set.of("expectedRevision","expectedTitle","expectedAuthor","expectedIsbn","title","author","isbn");
    private static final JsonFactory FACTORY=JsonFactory.builder().enable(StreamReadFeature.STRICT_DUPLICATE_DETECTION)
        .streamReadConstraints(StreamReadConstraints.builder().maxNestingDepth(2).maxStringLength(180).maxNameLength(32).maxNumberLength(1).build()).build();
    private static final ObjectMapper JSON=new ObjectMapper(FACTORY);
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    static LibraryDraftReplacementInput read(HttpServletRequest request){
        if(request.getContentLengthLong()>MAX_BYTES)throw tooLarge();
        try{
            byte[] bytes=request.getInputStream().readNBytes(MAX_BYTES+1);
            if(bytes.length>MAX_BYTES)throw tooLarge();
            if(request.getContentLengthLong()>=0&&request.getContentLengthLong()!=bytes.length)throw invalid();
            String text=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(var parser=FACTORY.createParser(text)){
                while(parser.nextToken()!=null){
                    if(parser.hasToken(JsonToken.FIELD_NAME)&&parser.currentName().equals("expectedRevision")){
                        if(parser.nextToken()!=JsonToken.VALUE_NUMBER_INT||!parser.getText().equals("0"))throw invalid();
                    }
                }
            }
            JsonNode node=JSON.reader().with(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(text);
            if(node==null||!node.isObject()||node.size()!=FIELDS.size()||!FIELDS.stream().allMatch(node::has)
                ||!node.get("expectedRevision").isIntegralNumber()||node.get("expectedRevision").intValue()!=0)throw invalid();
            return new LibraryDraftReplacementInput(
                new LibraryDraftTitle(field(node,"expectedTitle",180,false),field(node,"expectedAuthor",160,true),field(node,"expectedIsbn",24,true)),
                new LibraryDraftTitle(field(node,"title",180,false),field(node,"author",160,true),field(node,"isbn",24,true)));
        }catch(IOException malformed){throw invalid();}
    }
    private static String field(JsonNode node,String name,int max,boolean nullable){
        JsonNode value=node.get(name);
        if(nullable&&value.isNull())return null;
        if(!value.isTextual()||value.textValue().length()>max||(!nullable&&value.textValue().isBlank())
            ||value.textValue().codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))throw invalid();
        return value.textValue();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException tooLarge(){return new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);}
}

@Service
class SchoolLibraryService {
    private static final String MODULE="library";
    private static final String MANAGE="library.manage";
    private static final String STAFF_FIELDS="b.id,b.title,b.author,b.isbn,b.state,b.revision";
    private static final String COUNT="""
        (select count(*) from library_copy c where c.school_id=b.school_id and c.book_id=b.id and c.status='ACTIVE') as active_copies,
        (select count(*) from library_copy c where c.school_id=b.school_id and c.book_id=b.id and c.status='ACTIVE'
            and not exists(select 1 from library_loan loans where loans.school_id=c.school_id and loans.copy_id=c.id
                and loans.returned_at is null)) as available_copies
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolLibraryService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<StaffLibraryBook> inventory(String actor,UUID school,String search,int limit,UUID after,String state) {
        beginTitleAccess(actor,school,false);
        var selected=listing("select "+STAFF_FIELDS+","+COUNT+" from library_book b where b.school_id=:school",
            school,search,limit,after,state).query(StaffLibraryBook.class).list();
        titleAuthority(actor,school,false);
        return selected;
    }

    @Transactional(readOnly=true)
    LibraryInventorySummary inventorySummary(String actor,UUID school) {
        access(actor,school,false);
        // Both counts use one snapshot; copying or joining title rows would multiply inventory counts.
        var summary=db.sql("""
            select titles.draft_titles,titles.published_titles,titles.archived_titles,
                   copies.active_copies,copies.retired_copies
            from (
                select count(*) filter (where state='DRAFT') as draft_titles,
                       count(*) filter (where state='PUBLISHED') as published_titles,
                       count(*) filter (where state='ARCHIVED') as archived_titles
                from library_book where school_id=:school
            ) titles
            cross join (
                select count(*) filter (where status='ACTIVE') as active_copies,
                       count(*) filter (where status='RETIRED') as retired_copies
                from library_copy where school_id=:school
            ) copies
            """).param("school",school).query(LibraryInventorySummary.class).single();
        // The module lock stays held; discard the read if a concurrent grant or membership change removed access.
        requireInventory(actor,school);
        return summary;
    }

    @Transactional
    LibraryCatalogAvailable catalogAvailable(String actor,UUID school) {
        authorizeMember(actor,school);
        return new LibraryCatalogAvailable(true);
    }

    @Transactional
    List<MemberLibraryBook> catalog(String actor,UUID school,String search,int limit,UUID after) {
        authorizeMember(actor,school);
        return listing("select b.id as cursor,b.title,b.author,b.isbn,"+COUNT+"""
            from library_book b where b.school_id=:school and b.state='PUBLISHED'
            """,school,search,limit,after,null).query(MemberLibraryBook.class).list();
    }

    private void authorizeMember(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        boolean member=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                join school_module_catalog c on c.module_key='library'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=c.module_key
                where m.school_id=:school and m.subject=:actor and m.active and coalesce(setting.enabled,c.default_enabled))
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!member) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffLibraryBook staffBook(String actor,UUID school,UUID id) {
        beginTitleAccess(actor,school,false);
        var selected=titleRow(school,id);
        titleAuthority(actor,school,false);
        return selected.orElseThrow(SchoolLibraryService::notFound);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffLibraryBook create(String actor,UUID school,NewLibraryBook input) {
        beginTitleAccess(actor,school,true);
        UUID id=UUID.randomUUID();
        int added=db.sql("""
            insert into library_book(school_id,id,title,author,isbn) values(:school,:id,:title,:author,:isbn)
            on conflict do nothing
            """).param("school",school).param("id",id).param("title",plain(input.title(),false))
            .param("author",plain(input.author(),true),java.sql.Types.VARCHAR)
            .param("isbn",isbn(input.isbn()),java.sql.Types.VARCHAR).update();
        titleAuthority(actor,school,true);
        if(added!=1) throw conflict();
        audit(actor,school,id,"library.book.created");
        titleAuthority(actor,school,true);
        var selected=book(school,id,false);
        titleAuthority(actor,school,true);
        return selected;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LibraryDraftReplacementReview reviewDraftReplacement(String actor,UUID school,UUID id){
        replacementActor(actor);
        beginTitleAccess(actor,school,true);
        SchoolLibraryReservationService.lockEnabled(db,school);
        titleAuthority(actor,school,true);
        try{SchoolLibraryReservationService.bookLock(db,school,id,true);}
        catch(ResponseStatusException absent){titleAuthority(actor,school,true);throw absent;}
        titleAuthority(actor,school,true);
        var original=replaceableDraft(actor,school,id);
        return new LibraryDraftReplacementReview(school,id,original.revision(),title(original));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LibraryDraftReplacementReceipt replaceDraft(String actor,UUID school,UUID id,LibraryDraftReplacementInput input){
        replacementActor(actor);
        beginTitleAccess(actor,school,true);
        // Even when reservations are disabled, retain their configuration lock;
        // then take the same exclusive book row lock used by reservation/copy/loan writers.
        SchoolLibraryReservationService.lockEnabled(db,school);
        titleAuthority(actor,school,true);
        try{SchoolLibraryReservationService.bookLock(db,school,id,true);}
        catch(ResponseStatusException absent){titleAuthority(actor,school,true);throw absent;}
        titleAuthority(actor,school,true);
        var original=replaceableDraft(actor,school,id);
        var before=title(original);
        if(!before.equals(input.expected()))throw conflict();
        if(input.target().isbn()!=null&&input.target().isbn().isBlank())throw LibraryDraftReplacementInput.invalid();
        var target=new LibraryDraftTitle(plain(input.target().title(),false),plain(input.target().author(),true),isbn(input.target().isbn()));
        if(before.equals(target))throw conflict();
        UUID replacement=UUID.randomUUID();
        int archived=key("""
            update library_book set state='ARCHIVED',revision=revision+1
            where school_id=:school and id=:book and state='DRAFT' and revision=0
            """,school,id).update();
        titleAuthority(actor,school,true);
        if(archived!=1)throw conflict();
        int added=db.sql("""
            insert into library_book(school_id,id,title,author,isbn) values(:school,:id,:title,:author,:isbn)
            on conflict do nothing
            """).param("school",school).param("id",replacement).param("title",target.title())
            .param("author",target.author(),java.sql.Types.VARCHAR).param("isbn",target.isbn(),java.sql.Types.VARCHAR).update();
        titleAuthority(actor,school,true);
        if(added!=1)throw conflict();
        // Keep both existing append-only audit actions and bind each exact counterpart.
        int audits=db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:archive,:school,:actor,'library.book.archived',:original,:replacement),
                  (:create,:school,:actor,'library.book.created',:replacement,:original)
            """).param("archive",UUID.randomUUID()).param("create",UUID.randomUUID()).param("school",school)
            .param("actor",actor).param("original",id).param("replacement",replacement).update();
        var oldRecorded=titleRow(school,id);
        var newRecorded=titleRow(school,replacement);
        boolean history=hasRecordedCirculation(school,id)||hasRecordedCirculation(school,replacement);
        titleAuthority(actor,school,true);
        if(audits!=2||history||oldRecorded.isEmpty()||newRecorded.isEmpty()
            ||!oldRecorded.get().equals(new StaffLibraryBook(id,before.title(),before.author(),before.isbn(),"ARCHIVED",1,0,0))
            ||!newRecorded.get().equals(new StaffLibraryBook(replacement,target.title(),target.author(),target.isbn(),"DRAFT",0,0,0)))throw conflict();
        return new LibraryDraftReplacementReceipt(school,id,1,replacement,0,before,target);
    }

    private StaffLibraryBook replaceableDraft(String actor,UUID school,UUID id){
        var selected=titleRow(school,id);
        boolean history=hasRecordedCirculation(school,id);
        titleAuthority(actor,school,true);
        var draft=selected.orElseThrow(SchoolLibraryService::notFound);
        if(!draft.state().equals("DRAFT")||draft.revision()!=0||history||draft.activeCopies()!=0||draft.availableCopies()!=0)throw conflict();
        return draft;
    }

    private boolean hasRecordedCirculation(UUID school,UUID id){
        return key("""
            select exists(select 1 from library_copy where school_id=:school and book_id=:book)
                or exists(select 1 from library_loan where school_id=:school and book_id=:book)
                or exists(select 1 from library_reservation where school_id=:school and book_id=:book)
            """,school,id).query(Boolean.class).single();
    }
    private static LibraryDraftTitle title(StaffLibraryBook row){return new LibraryDraftTitle(row.title(),row.author(),row.isbn());}
    private static void replacementActor(String actor){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffLibraryBook change(String actor,UUID school,UUID id,LibraryBookState input) {
        beginTitleAccess(actor,school,true);
        var locked=key("select state from library_book where school_id=:school and id=:book for update",school,id)
            .query(String.class).optional();
        titleAuthority(actor,school,true);
        locked.orElseThrow(SchoolLibraryService::notFound);
        if(input.state().equals("ARCHIVED")) {
            boolean outstanding=key("""
                select exists(select 1 from library_loan where school_id=:school and book_id=:book and returned_at is null)
                """,school,id).query(Boolean.class).single();
            titleAuthority(actor,school,true);
            if(outstanding) throw conflict();
        }
        int changed=key("""
            update library_book set state=:state,revision=revision+1
            where school_id=:school and id=:book and revision=:expected and state<>'ARCHIVED' and state<>:state
            """,school,id).param("state",input.state()).param("expected",input.expectedRevision()).update();
        titleAuthority(actor,school,true);
        if(changed!=1) throw conflict();
        audit(actor,school,id,"library.book."+input.state().toLowerCase(Locale.ROOT));
        titleAuthority(actor,school,true);
        var saved=titleRow(school,id);
        titleAuthority(actor,school,true);
        var recorded=saved.orElseThrow(SchoolLibraryService::conflict);
        if(!recorded.id().equals(id)||!recorded.state().equals(input.state())||
            recorded.revision()!=input.expectedRevision()+1) throw conflict();
        return recorded;
    }

    private Optional<StaffLibraryBook> titleRow(UUID school,UUID id) {
        return key("select "+STAFF_FIELDS+","+COUNT+" from library_book b where b.school_id=:school and b.id=:book",
            school,id).query(StaffLibraryBook.class).optional();
    }

    private void beginTitleAccess(String actor,UUID school,boolean write) {
        schools.scope(school);
        titleAuthority(actor,school,write);
        // Same module -> title row lock order as the ordinary state action.
        SchoolModuleService.lock(db,school,MODULE,true);
        titleAuthority(actor,school,write);
    }

    private void titleAuthority(String actor,UUID school,boolean write) {
        boolean permitted=db.sql("""
            select exists(select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog catalog on catalog.module_key='library'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=catalog.module_key
                where m.school_id=:school and m.subject=:actor and m.active
                  and (rp.permission='library.manage' or (not :write and rp.permission='library.read'))
                  and coalesce(setting.enabled,catalog.default_enabled))
            """).param("school",school).param("actor",actor).param("write",write).query(Boolean.class).single();
        if(!permitted) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional
    List<LibraryCopy> copies(String actor,UUID school,UUID book,int limit,UUID after) {
        access(actor,school,false);
        book(school,book,false);
        var query=key("""
            select id,accession_code,status,revision from library_copy where school_id=:school and book_id=:book
            """+(after==null?"":" and id>:after")+" order by id limit :limit",school,book).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(LibraryCopy.class).list();
    }

    @Transactional
    LibraryAccessionRecord byAccession(String actor,UUID school,UUID book,String code) {
        if(code==null||!code.matches("^[A-Z0-9][A-Z0-9.-]{0,39}$"))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        access(actor,school,false);
        var copy=key("""
            select book_id,accession_code,status,revision from library_copy
            where school_id=:school and book_id=:book and accession_code=:code
            """,school,book).param("code",code).query(LibraryAccessionRecord.class).optional();
        // Retired inventory is still readable; no borrower, loan or availability is consulted.
        requireInventory(actor,school);
        return copy.orElseThrow(SchoolLibraryService::notFound);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LibraryCopy addCopy(String actor,UUID school,UUID book,AddLibraryCopy input) {
        beginTitleAccess(actor,school,true);
        boolean reservations=SchoolLibraryReservationService.lockEnabled(db,school);
        titleAuthority(actor,school,true);
        final String state;
        try {
            state=reservations?SchoolLibraryReservationService.bookLock(db,school,book,true):book(school,book,true).state();
        }catch(ResponseStatusException absent){
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND)titleAuthority(actor,school,true);
            throw absent;
        }
        titleAuthority(actor,school,true);
        if(state.equals("ARCHIVED")) throw conflict();
        String code=input.accessionCode().strip().toUpperCase(Locale.ROOT);
        if(!code.matches("^[A-Z0-9][A-Z0-9.-]{0,39}$")) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        UUID copy=UUID.randomUUID();
        int added=key("""
            insert into library_copy(school_id,book_id,id,accession_code) values(:school,:book,:id,:code)
            on conflict do nothing
            """,school,book).param("id",copy).param("code",code).update();
        titleAuthority(actor,school,true);
        if(added!=1) throw conflict();
        audit(actor,school,copy,"library.copy.added");
        titleAuthority(actor,school,true);
        var recorded=singleCopy(school,book,copy);
        titleAuthority(actor,school,true);
        if(!recorded.equals(new LibraryCopy(copy,code,"ACTIVE",0)))throw conflict();
        return recorded;
    }

    @Transactional
    LibraryCopy retire(String actor,UUID school,UUID book,UUID copy,RetireLibraryCopy input) {
        access(actor,school,true);
        if(SchoolLibraryReservationService.lockEnabled(db,school))SchoolLibraryReservationService.bookLock(db,school,book,true);
        key("select status from library_copy where school_id=:school and book_id=:book and id=:copy for update",school,book)
            .param("copy",copy).query(String.class).optional().orElseThrow(SchoolLibraryService::notFound);
        schools.require(actor,school,MANAGE);
        if(db.sql("""
            select exists(select 1 from library_loan where school_id=:school and copy_id=:copy and returned_at is null)
            """).param("school",school).param("copy",copy).query(Boolean.class).single()) throw conflict();
        int changed=key("""
            update library_copy set status='RETIRED',revision=revision+1
            where school_id=:school and book_id=:book and id=:copy and status='ACTIVE' and revision=:expected
            """,school,book).param("copy",copy).param("expected",input.expectedRevision()).update();
        if(changed!=1) throw conflict();
        audit(actor,school,copy,"library.copy.retired");
        return singleCopy(school,book,copy);
    }

    private StaffLibraryBook book(UUID school,UUID id,boolean lock) {
        return key("select "+STAFF_FIELDS+","+COUNT+" from library_book b where b.school_id=:school and b.id=:book"+
            (lock?" for share of b":""),school,id).query(StaffLibraryBook.class).optional().orElseThrow(SchoolLibraryService::notFound);
    }
    private LibraryCopy singleCopy(UUID school,UUID book,UUID copy) {
        return key("""
            select id,accession_code,status,revision from library_copy where school_id=:school and book_id=:book and id=:copy
            """,school,book).param("copy",copy).query(LibraryCopy.class).optional().orElseThrow(SchoolLibraryService::notFound);
    }

    private JdbcClient.StatementSpec listing(String sql,UUID school,String search,int limit,UUID after,String state) {
        String name=plain(search,true);
        String canonical=name==null?null:canonicalIsbn(name);
        boolean isbnAlias=canonical!=null&&!canonical.equals(name);
        var query=db.sql(sql+(state==null?"":" and b.state=:state")+
            (name==null?"":" and (starts_with(lower(b.title),lower(:search)) or starts_with(lower(b.author),lower(:search)) or starts_with(b.isbn,:search)"
                +(isbnAlias?" or b.isbn=:canonicalIsbn":"")+")")+
            (after==null?"":" and b.id>:after")+" order by b.id limit :limit").param("school",school).param("limit",limit);
        if(state!=null) query.param("state",state);
        if(name!=null) query.param("search",name);
        if(isbnAlias) query.param("canonicalIsbn",canonical);
        if(after!=null) query.param("after",after);
        return query;
    }

    private void access(String actor,UUID school,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        if(write) schools.require(actor,school,MANAGE);
        else requireInventory(actor,school);
    }

    private void requireInventory(String actor,UUID school) {
        if(!schools.hasPermission(actor,school,MANAGE)&&!schools.hasPermission(actor,school,"library.read"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private static String isbn(String raw) {
        if(raw==null||raw.isBlank()) return null;
        String canonical=canonicalIsbn(raw);
        if(canonical==null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return canonical;
    }

    private static String canonicalIsbn(String raw) {
        String value=raw.replace("-","").replace(" ","").toUpperCase(Locale.ROOT);
        if(value.matches("^[0-9]{9}[0-9X]$")) {
            int check=0;
            for(int i=0;i<10;i++) check+=(10-i)*(value.charAt(i)=='X'?10:value.charAt(i)-'0');
            if(check%11!=0) return null;
            String stem="978"+value.substring(0,9);
            return stem+check13(stem);
        }
        if(value.matches("^97[89][0-9]{10}$")&&value.charAt(12)-'0'==check13(value.substring(0,12))) return value;
        return null;
    }

    private static int check13(String digits) {
        int sum=0; for(int i=0;i<12;i++) sum+=(i%2==0?1:3)*(digits.charAt(i)-'0');
        return (10-sum%10)%10;
    }
    private static String plain(String value,boolean optional) {
        if(optional&&(value==null||value.isBlank())) return null;
        String cleaned=value.strip();
        if(cleaned.isBlank()||cleaned.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return cleaned;
    }
    private JdbcClient.StatementSpec key(String sql,UUID school,UUID book) {
        return db.sql(sql).param("school",school).param("book",book);
    }
    private void audit(String actor,UUID school,UUID item,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:item)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("item",item).update();
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
