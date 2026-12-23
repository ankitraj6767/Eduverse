package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.HashSet;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/** Exact known V42 recorded intent observation, not actor proof or a money movement. */
@RestController
@RequestMapping("/api/v1/schools/{school}/fee-invoices/{invoice}/recorded-payments")
class RecordedFeeIntentObservation {
    private final FeeRecordedPaymentService service;
    RecordedFeeIntentObservation(FeeRecordedPaymentService service){this.service=service;}

    @PostMapping(value="/recorded-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<RecordedFeePayment> observe(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice,
        @RequestBody ExactRecordedFeeIntent input,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.observeRecorded(SchoolDirectory.subject(jwt),school,invoice,input.value()));
        }catch(ResponseStatusException denied){
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        }
    }
}

@JsonDeserialize(using=ExactRecordedFeeIntent.Decode.class)
record ExactRecordedFeeIntent(NewRecordedFeePayment value){
    @Override public String toString(){return "ExactRecordedFeeIntent";}
    static final class Decode extends JsonDeserializer<ExactRecordedFeeIntent>{
        @Override public ExactRecordedFeeIntent deserialize(JsonParser p,DeserializationContext ctx)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(ctx);
            var seen=new HashSet<String>();
            UUID operation=null;String method=null;Long amount=null;LocalDate day=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||!seen.add(p.currentName()))return bad(ctx);
                String key=p.currentName();JsonToken token=p.nextToken();
                if(key.equals("amountMinor")){
                    if(token!=JsonToken.VALUE_NUMBER_INT||!p.getText().matches("[1-9][0-9]{0,15}"))return bad(ctx);
                    amount=p.getLongValue();
                    if(amount>9007199254740991L)return bad(ctx);
                    continue;
                }
                if(token!=JsonToken.VALUE_STRING)return bad(ctx);
                String text=p.getText();
                switch(key){
                    case "operationId" -> {
                        if(!text.matches("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"))return bad(ctx);
                        operation=UUID.fromString(text);
                    }
                    case "method" -> {
                        if(!text.matches("CASH|BANK_TRANSFER|CHEQUE|OTHER"))return bad(ctx);
                        method=text;
                    }
                    case "receivedOn" -> {
                        // Canonical ISO LocalDate; historical dates are not tested for new-record eligibility.
                        try{day=LocalDate.parse(text);}catch(DateTimeParseException invalid){return bad(ctx);}
                        if(!day.toString().equals(text))return bad(ctx);
                    }
                    default -> {return bad(ctx);}
                }
            }
            if(operation==null||method==null||amount==null||day==null||p.nextToken()!=null)return bad(ctx);
            return new ExactRecordedFeeIntent(new NewRecordedFeePayment(operation,method,amount,day));
        }
        private static <T>T bad(DeserializationContext ctx)throws IOException{
            return ctx.reportInputMismatch(ExactRecordedFeeIntent.class,"Expected exact recorded receipt intent");
        }
    }
}
