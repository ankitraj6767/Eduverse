package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import java.util.function.Supplier;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/** Existing configuration authority; no applicant, publication, or submission operations. */
@RestController
@RequestMapping("/api/v1/schools/{school}/admission-forms/reviewed-drafts")
class ReviewedAdmissionForms {
    private final PublicAdmissionFormService forms;
    ReviewedAdmissionForms(PublicAdmissionFormService forms){this.forms=forms;}

    @PostMapping
    ResponseEntity<?> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam MultiValueMap<String,String> query,@RequestBody ReviewedAdmissionFormDraftInput body) {
        return privateResult(HttpStatus.CREATED,query,()->forms.createReviewedDraft(SchoolDirectory.subject(jwt),school,body.form()));
    }

    @GetMapping("/{form}")
    ResponseEntity<?> point(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID form,@RequestParam MultiValueMap<String,String> query) {
        return privateResult(HttpStatus.OK,query,()->forms.reviewedDraftPoint(SchoolDirectory.subject(jwt),school,form));
    }

    @ExceptionHandler(HttpMessageNotReadableException.class)
    ResponseEntity<ProblemDetail> invalidBody(){
        return ResponseEntity.badRequest().cacheControl(CacheControl.noStore())
            .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(HttpStatus.BAD_REQUEST));
    }

    private static ResponseEntity<?> privateResult(HttpStatus success,MultiValueMap<String,String> query,
        Supplier<ManagedAdmissionForm> result){
        try{
            if(!query.isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            return ResponseEntity.status(success).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_JSON).body(result.get());
        }catch(ResponseStatusException denied){
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(denied.getStatusCode()));
        }
    }
}

@JsonDeserialize(using=ReviewedAdmissionFormDraftInput.Decode.class)
record ReviewedAdmissionFormDraftInput(NewPublicForm form) {
    private static boolean canonical(String value,int max,boolean empty){
        return value!=null&&value.length()<=max&&value.equals(value.strip())&&(empty||!value.isBlank())&&
            value.codePoints().noneMatch(c->Character.isISOControl(c)||Character.getType(c)==Character.SURROGATE||
                Character.getType(c)==Character.FORMAT||Character.getType(c)==Character.LINE_SEPARATOR||
                Character.getType(c)==Character.PARAGRAPH_SEPARATOR);
    }
    static NewPublicForm exact(NewPublicForm input){
        if(input==null||input.pipelineId()==null||input.pipelineId().equals(new UUID(0,0))||
            input.formKey()==null||input.formKey().length()>48||!input.formKey().matches("[a-z0-9]+(-[a-z0-9]+)*")||
            !canonical(input.title(),100,false)||!canonical(input.guidance(),600,true)||
            input.questions()==null||input.questions().size()>8)throw invalid();
        var keys=new HashSet<String>();var questions=new ArrayList<AdmissionQuestion>();
        for(var question:input.questions()){
            if(question==null||question.key()==null||!question.key().matches("[a-z][a-z0-9-]{0,23}")||
                !keys.add(question.key())||!canonical(question.label(),100,false)||question.required()==null||
                question.options()==null||question.options().size()<2||question.options().size()>10||
                question.options().stream().anyMatch(option->!canonical(option,60,false))||
                new HashSet<>(question.options()).size()!=question.options().size())throw invalid();
            questions.add(new AdmissionQuestion(question.key(),question.label(),question.required(),List.copyOf(question.options())));
        }
        return new NewPublicForm(input.pipelineId(),input.formKey(),input.title(),input.guidance(),List.copyOf(questions));
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}

    static final class Decode extends JsonDeserializer<ReviewedAdmissionFormDraftInput> {
        @Override public ReviewedAdmissionFormDraftInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(!p.isExpectedStartObjectToken())return malformed(c);
            var fields=new HashSet<String>();
            String pipeline=null,key=null,title=null,guidance=null;
            List<AdmissionQuestion> questions=null;
            while(p.nextToken()==JsonToken.FIELD_NAME){
                String field=p.currentName();
                if(!fields.add(field))return malformed(c);
                p.nextToken();
                switch(field){
                    case "pipelineId" -> pipeline=text(p,c,36);
                    case "formKey" -> key=text(p,c,48);
                    case "title" -> title=text(p,c,100);
                    case "guidance" -> guidance=text(p,c,600);
                    case "questions" -> questions=questions(p,c);
                    default -> {return malformed(c);}
                }
            }
            if(p.currentToken()!=JsonToken.END_OBJECT||fields.size()!=5||pipeline==null||
                !pipeline.matches("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")||p.nextToken()!=null)return malformed(c);
            try{return new ReviewedAdmissionFormDraftInput(exact(new NewPublicForm(UUID.fromString(pipeline),key,title,guidance,questions)));}
            catch(ResponseStatusException invalid){return malformed(c);}
        }
        private static List<AdmissionQuestion> questions(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_ARRAY)return malformed(c);
            var rows=new ArrayList<AdmissionQuestion>();
            while(p.nextToken()!=JsonToken.END_ARRAY){
                if(p.currentToken()!=JsonToken.START_OBJECT||rows.size()>=8)return malformed(c);
                var fields=new HashSet<String>();String key=null,label=null;Boolean required=null;List<String> options=null;
                while(p.nextToken()==JsonToken.FIELD_NAME){
                    var field=p.currentName();if(!fields.add(field))return malformed(c);p.nextToken();
                    switch(field){
                        case "key" -> key=text(p,c,24);
                        case "label" -> label=text(p,c,100);
                        case "required" -> {
                            if(p.currentToken()!=JsonToken.VALUE_TRUE&&p.currentToken()!=JsonToken.VALUE_FALSE)return malformed(c);
                            required=p.getBooleanValue();
                        }
                        case "options" -> options=options(p,c);
                        default -> {return malformed(c);}
                    }
                }
                if(p.currentToken()!=JsonToken.END_OBJECT||fields.size()!=4)return malformed(c);
                rows.add(new AdmissionQuestion(key,label,required,options));
            }
            return List.copyOf(rows);
        }
        private static List<String> options(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_ARRAY)return malformed(c);
            var values=new ArrayList<String>();
            while(p.nextToken()!=JsonToken.END_ARRAY){
                if(values.size()>=10)return malformed(c);
                values.add(text(p,c,60));
            }
            return List.copyOf(values);
        }
        private static String text(JsonParser p,DeserializationContext c,int max)throws IOException{
            if(p.currentToken()!=JsonToken.VALUE_STRING||p.getTextLength()>max)return malformed(c);
            return p.getText();
        }
        private static <T> T malformed(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ReviewedAdmissionFormDraftInput.class,"Expected exact bounded reviewed admission form fields");
        }
    }
}
