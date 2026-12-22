package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.util.Set;
import java.util.UUID;
import org.springframework.dao.DataAccessException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/** Default-off known custom-page routes. Existing homepage/Programs untouched. */
@RestController
class SchoolCustomPages {
    private static final String PRIVATE="/api/v1/schools/{school}/website/custom-pages/{page}";
    private final CustomPageService pages;
    SchoolCustomPages(CustomPageService pages){this.pages=pages;}

    @GetMapping(PRIVATE+"/draft")
    ResponseEntity<CustomPageDraftView> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,HttpServletRequest request){
        noQuery(request);
        return ok(pages.draft(SchoolDirectory.subject(jwt),scope(school,page)));
    }
    @PutMapping(value=PRIVATE+"/draft",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<CustomPageDraftView> save(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,HttpServletRequest request){
        noQuery(request);
        var scope=scope(school,page);
        return ok(pages.save(SchoolDirectory.subject(jwt),scope,CustomPageInput.draft(scope.pageKey(),body(request))));
    }
    @GetMapping(PRIVATE+"/publication")
    ResponseEntity<CustomPagePublicationView> publication(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,HttpServletRequest request){
        noQuery(request);
        return ok(pages.publication(SchoolDirectory.subject(jwt),scope(school,page)));
    }
    @GetMapping(PRIVATE+"/publication/review/{action}")
    ResponseEntity<CustomPagePublicationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,@PathVariable String action,HttpServletRequest request){
        noQuery(request);
        return ok(pages.review(SchoolDirectory.subject(jwt),scope(school,page),action(action)));
    }
    @PutMapping(value=PRIVATE+"/publication/{action}/{event}",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<CustomPagePublicationReceipt> change(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,@PathVariable String action,@PathVariable String event,HttpServletRequest request){
        noQuery(request);
        var result=pages.change(SchoolDirectory.subject(jwt),scope(school,page),action(action),CustomPageInput.publication(body(request)),id(event));
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
    }
    @GetMapping(PRIVATE+"/publication/receipts/{event}")
    ResponseEntity<CustomPagePublicationReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String page,@PathVariable String event,HttpServletRequest request){
        var parameters=request.getParameterMap();
        if(!parameters.keySet().equals(Set.of("action","expectedPublicationRevision","expectedDraftRevision"))||
            parameters.values().stream().anyMatch(v->v.length!=1))throw new CustomPageInput.Invalid();
        var input=new CustomPagePublicationInput(integer(request.getParameter("expectedPublicationRevision"),0,CustomPageInput.MAX_REVISION-1),
            integer(request.getParameter("expectedDraftRevision"),1,CustomPageInput.MAX_REVISION));
        return ok(pages.receipt(SchoolDirectory.subject(jwt),scope(school,page),action(request.getParameter("action")),input,id(event)));
    }
    @GetMapping("/api/v1/public/schools/{slug}/pages/{page}")
    ResponseEntity<CustomPublicPageView> publicPage(@PathVariable String slug,@PathVariable String page,HttpServletRequest request){
        noQuery(request);
        return ok(pages.publicPage(slug,page));
    }
    private static CustomPageScope scope(String school,String page){return new CustomPageScope(id(school),CustomPageInput.pageKey(page));}
    private static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw new CustomPageInput.Invalid();
        try{
            UUID id=UUID.fromString(raw);
            if(!id.toString().equals(raw)||id.equals(new UUID(0,0)))throw new CustomPageInput.Invalid();
            return id;
        }catch(IllegalArgumentException e){throw new CustomPageInput.Invalid();}
    }
    private static CustomPageChange action(String raw){
        return switch(raw==null?"":raw){
            case "publish"->CustomPageChange.PUBLISH;
            case "withdraw"->CustomPageChange.WITHDRAW;
            default->throw new CustomPageInput.Invalid();
        };
    }
    private static long integer(String raw,long min,long max){
        if(raw==null||!raw.matches("0|[1-9][0-9]{0,15}"))throw new CustomPageInput.Invalid();
        try{long result=Long.parseLong(raw);if(result<min||result>max)throw new CustomPageInput.Invalid();return result;}
        catch(NumberFormatException invalid){throw new CustomPageInput.Invalid();}
    }
    private static byte[] body(HttpServletRequest request){
        if(request.getContentLengthLong()>CustomPageInput.MAX_BYTES)throw new CustomPageInput.TooLarge();
        try{return request.getInputStream().readNBytes(CustomPageInput.MAX_BYTES+1);}
        catch(IOException unreadable){throw new CustomPageInput.Invalid();}
    }
    private static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new CustomPageInput.Invalid();
    }
    private static <T> ResponseEntity<T> ok(T value){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value);}
    private static ResponseEntity<ProblemDetail> error(org.springframework.http.HttpStatusCode status){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(ProblemDetail.forStatus(status));
    }
    @ExceptionHandler(CustomPageInput.Invalid.class)
    ResponseEntity<ProblemDetail> invalid(){return error(HttpStatus.BAD_REQUEST);}
    @ExceptionHandler(CustomPageInput.TooLarge.class)
    ResponseEntity<ProblemDetail> oversized(){return error(HttpStatus.PAYLOAD_TOO_LARGE);}
    @ExceptionHandler(ResponseStatusException.class)
    ResponseEntity<ProblemDetail> rejected(ResponseStatusException exception){return error(exception.getStatusCode());}
    @ExceptionHandler(DuplicateKeyException.class)
    ResponseEntity<ProblemDetail> duplicate(){return error(HttpStatus.CONFLICT);}
    @ExceptionHandler(DataAccessException.class)
    ResponseEntity<ProblemDetail> unavailable(){return error(HttpStatus.SERVICE_UNAVAILABLE);}
}
