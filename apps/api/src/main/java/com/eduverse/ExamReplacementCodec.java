package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=ExamReplacementCodec.Review.class)
record ExamReplacementReviewInput(ExamDraftInterval target){}
@JsonDeserialize(using=ExamReplacementCodec.Confirm.class)
record ExamReplacementConfirmInput(ExamDraftInterval target,String reviewedTimezone,LocalDate reviewedSchoolDay,String expectedFingerprint,UUID operationId){}

final class ExamReplacementCodec{
    private static final Set<String> TARGET=Set.of("targetDay","startsAt","endsAt");
    private static final Set<String> PROOF=Set.of("targetDay","startsAt","endsAt","reviewedTimezone","reviewedSchoolDay","expectedFingerprint");
    private static final Set<String> CONFIRM=Set.of("targetDay","startsAt","endsAt","reviewedTimezone","reviewedSchoolDay","expectedFingerprint","operationId");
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
    static ExamReplacementConfirmInput receipt(String operation,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(PROOF))throw invalid();
        var fields=new HashMap<String,String>();
        for(var entry:params.entrySet()){
            if(entry.getValue().length!=1||entry.getValue()[0]==null)throw invalid();
            fields.put(entry.getKey(),entry.getValue()[0]);
        }
        return confirm(fields,id(operation));
    }
    private static ExamDraftInterval target(Map<String,String> fields){
        LocalDate date=date(fields.get("targetDay"));
        String start=fields.get("startsAt"),end=fields.get("endsAt");
        if(!start.matches("(?:[01][0-9]|2[0-3]):[0-5][0-9]")||!end.matches("(?:[01][0-9]|2[0-3]):[0-5][0-9]")||
            !LocalTime.parse(end).isAfter(LocalTime.parse(start)))throw invalid();
        return new ExamDraftInterval(date,start,end);
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.DateTimeException bad){throw invalid();}
    }
    private static ExamReplacementConfirmInput confirm(Map<String,String> fields,UUID operation){
        String timezone=fields.get("reviewedTimezone"),fingerprint=fields.get("expectedFingerprint");
        if(timezone==null||timezone.length()>64||!ZoneId.getAvailableZoneIds().contains(timezone)||
            fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))throw invalid();
        return new ExamReplacementConfirmInput(target(fields),timezone,date(fields.get("reviewedSchoolDay")),fingerprint,operation);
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
    static class Review extends JsonDeserializer<ExamReplacementReviewInput>{
        @Override public ExamReplacementReviewInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            return new ExamReplacementReviewInput(target(fields(p,c,TARGET)));
        }
    }
    static class Confirm extends JsonDeserializer<ExamReplacementConfirmInput>{
        @Override public ExamReplacementConfirmInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var f=fields(p,c,CONFIRM);return confirm(f,id(f.get("operationId")));
        }
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static <T>T malformed(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(ExamReplacementConfirmInput.class,"Expected exact reviewed draft replacement");
    }
}
