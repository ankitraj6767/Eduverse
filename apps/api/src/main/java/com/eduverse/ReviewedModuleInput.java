package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=ReviewedModuleInput.Decode.class)
record ReviewedModuleInput(UUID operationId,boolean beforeEnabled,long beforeRevision,boolean enabled){
    private static final long MAX_REVISION=9007199254740990L;
    static ReviewedModuleInput parseReceipt(String operation,String beforeRevision,String beforeEnabled,String enabled){
        if(beforeRevision==null||!beforeRevision.matches("0|[1-9][0-9]{0,15}"))throw invalid();
        try{
            long revision=Long.parseLong(beforeRevision);
            return checked(id(operation),booleanValue(beforeEnabled),revision,booleanValue(enabled));
        }catch(NumberFormatException ex){throw invalid();}
    }
    static String module(String raw){
        if(raw==null||!raw.matches("[a-z][a-z0-9_-]{0,39}"))throw invalid();
        return raw;
    }
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            UUID parsed=UUID.fromString(raw);
            if(!parsed.toString().equals(raw)||(parsed.getMostSignificantBits()==0&&parsed.getLeastSignificantBits()==0))throw invalid();
            return parsed;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static boolean booleanValue(String raw){
        if("true".equals(raw))return true;
        if("false".equals(raw))return false;
        throw invalid();
    }
    private static ReviewedModuleInput checked(UUID operation,boolean before,long revision,boolean enabled){
        if(revision<0||revision>MAX_REVISION)throw invalid();
        return new ReviewedModuleInput(operation,before,revision,enabled);
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static class Decode extends JsonDeserializer<ReviewedModuleInput>{
        @Override public ReviewedModuleInput deserialize(JsonParser p,DeserializationContext context)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(context);
            var keys=new HashSet<String>();UUID op=null;Boolean before=null,target=null;Long rev=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||keys.size()>=4)return malformed(context);
                String key=p.currentName();
                if(!keys.add(key))return malformed(context);
                var token=p.nextToken();
                switch(key){
                    case "operationId" -> {if(token!=JsonToken.VALUE_STRING)return malformed(context);op=id(p.getText());}
                    case "beforeEnabled" -> {if(token!=JsonToken.VALUE_TRUE&&token!=JsonToken.VALUE_FALSE)return malformed(context);before=token==JsonToken.VALUE_TRUE;}
                    case "enabled" -> {if(token!=JsonToken.VALUE_TRUE&&token!=JsonToken.VALUE_FALSE)return malformed(context);target=token==JsonToken.VALUE_TRUE;}
                    case "beforeRevision" -> {if(token!=JsonToken.VALUE_NUMBER_INT)return malformed(context);rev=p.getLongValue();}
                    default -> {return malformed(context);}
                }
            }
            if(!keys.equals(Set.of("operationId","beforeEnabled","beforeRevision","enabled"))||p.nextToken()!=null)return malformed(context);
            return checked(op,before,rev,target);
        }
        private static <T>T malformed(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(ReviewedModuleInput.class,"Expected exact reviewed module change");
        }
    }
}
record ReviewedModuleReview(String module,boolean beforeEnabled,long beforeRevision,boolean targetEnabled,UUID operationId){}
record ReviewedModuleReceipt(String module,UUID operationId,boolean beforeEnabled,long beforeRevision,
    boolean recordedEnabled,long recordedRevision){}
record ReviewedModuleResult(boolean created,ReviewedModuleReceipt receipt){}
