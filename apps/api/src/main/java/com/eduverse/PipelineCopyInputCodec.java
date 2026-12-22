package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=PipelineCopyInputCodec.Review.class)
record PipelineCopyReviewInput(String label){}
@JsonDeserialize(using=PipelineCopyInputCodec.Confirm.class)
record PipelineCopyConfirmInput(String label,String expectedFingerprint,UUID operationId){}

final class PipelineCopyInputCodec{
    private PipelineCopyInputCodec(){}
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            var id=UUID.fromString(raw);
            if(!id.toString().equals(raw)||(id.getMostSignificantBits()==0&&id.getLeastSignificantBits()==0))throw invalid();
            return id;
        }catch(IllegalArgumentException bad){throw invalid();}
    }
    static String label(String raw){
        if(raw==null||raw.length()>100||raw.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE))
            throw invalid();
        String label=raw.strip();
        if(label.isBlank())throw invalid();
        return label;
    }
    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static Map<String,String> fields(JsonParser p,DeserializationContext context,Set<String> expected)throws IOException{
        if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(context);
        var fields=new HashMap<String,String>();
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME||fields.size()>=expected.size())return malformed(context);
            String key=p.currentName();
            if(!expected.contains(key)||fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return malformed(context);
            fields.put(key,p.getText());
        }
        if(!fields.keySet().equals(expected)||p.nextToken()!=null)return malformed(context);
        return fields;
    }
    static class Review extends JsonDeserializer<PipelineCopyReviewInput>{
        @Override public PipelineCopyReviewInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            return new PipelineCopyReviewInput(label(fields(p,c,Set.of("label")).get("label")));
        }
    }
    static class Confirm extends JsonDeserializer<PipelineCopyConfirmInput>{
        @Override public PipelineCopyConfirmInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var f=fields(p,c,Set.of("label","expectedFingerprint","operationId"));
            if(!f.get("expectedFingerprint").matches("[a-f0-9]{64}"))return malformed(c);
            return new PipelineCopyConfirmInput(label(f.get("label")),f.get("expectedFingerprint"),id(f.get("operationId")));
        }
    }
    private static <T>T malformed(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(PipelineCopyConfirmInput.class,"Expected exact immutable admission pipeline copy");
    }
}
