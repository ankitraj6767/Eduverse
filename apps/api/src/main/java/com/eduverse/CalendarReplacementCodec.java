package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=CalendarReplacementCodec.Review.class)
record CalendarReplacementReviewInput(CalendarDraftInterval target){}
@JsonDeserialize(using=CalendarReplacementCodec.Confirm.class)
record CalendarReplacementConfirmInput(CalendarDraftInterval target,String reviewedTimezone,LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId){}

final class CalendarReplacementCodec{
    private static final Set<String> TARGET=Set.of("targetStartsOn","targetEndsOn");
    private static final Set<String> PROOF=Set.of("targetStartsOn","targetEndsOn","reviewedTimezone","reviewedSchoolDay","expectedFingerprint");
    private static final Set<String> CONFIRM=Set.of("targetStartsOn","targetEndsOn","reviewedTimezone","reviewedSchoolDay","expectedFingerprint","operationId");
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            var id=UUID.fromString(raw);
            if(!id.toString().equals(raw)||(id.getMostSignificantBits()==0&&id.getLeastSignificantBits()==0))throw invalid();
            return id;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    static CalendarReplacementConfirmInput receipt(String operation,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(PROOF))throw invalid();
        var fields=new HashMap<String,String>();
        for(var entry:params.entrySet()){
            if(entry.getValue().length!=1||entry.getValue()[0]==null)throw invalid();
            fields.put(entry.getKey(),entry.getValue()[0]);
        }
        return confirm(fields,id(operation));
    }
    private static CalendarDraftInterval target(Map<String,String> fields){
        var start=date(fields.get("targetStartsOn"));
        var end=date(fields.get("targetEndsOn"));
        if(start.getYear()<1900||end.getYear()>9999||start.isAfter(end)||
            java.time.temporal.ChronoUnit.DAYS.between(start,end)>366)throw invalid();
        return new CalendarDraftInterval(start,end);
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.DateTimeException bad){throw invalid();}
    }
    private static CalendarReplacementConfirmInput confirm(Map<String,String> fields,UUID operation){
        String timezone=fields.get("reviewedTimezone"),fingerprint=fields.get("expectedFingerprint");
        if(timezone==null||timezone.length()>64||!ZoneId.getAvailableZoneIds().contains(timezone)||
            fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))throw invalid();
        return new CalendarReplacementConfirmInput(target(fields),timezone,date(fields.get("reviewedSchoolDay")),fingerprint,operation);
    }
    private static Map<String,String> fields(JsonParser p,DeserializationContext c,Set<String> expected)throws IOException{
        if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(c);
        var fields=new HashMap<String,String>();
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME||fields.size()>=expected.size())return malformed(c);
            String key=p.currentName();if(!expected.contains(key)||fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return malformed(c);
            fields.put(key,p.getText());
        }
        if(!fields.keySet().equals(expected)||p.nextToken()!=null)return malformed(c);
        return fields;
    }
    static class Review extends JsonDeserializer<CalendarReplacementReviewInput>{
        @Override public CalendarReplacementReviewInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            return new CalendarReplacementReviewInput(target(fields(p,c,TARGET)));
        }
    }
    static class Confirm extends JsonDeserializer<CalendarReplacementConfirmInput>{
        @Override public CalendarReplacementConfirmInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var f=fields(p,c,CONFIRM);return confirm(f,id(f.get("operationId")));
        }
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static <T>T malformed(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(CalendarReplacementConfirmInput.class,"Expected exact reviewed draft replacement");
    }
}
