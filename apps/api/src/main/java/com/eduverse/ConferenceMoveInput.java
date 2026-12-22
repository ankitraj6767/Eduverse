package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=ConferenceMoveInput.Decode.class)
record ConferenceMoveInput(String expectedFingerprint){
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try{
            var id=UUID.fromString(raw);
            if(!id.toString().equals(raw)||(id.getLeastSignificantBits()==0&&id.getMostSignificantBits()==0))throw invalid();
            return id;
        }catch(IllegalArgumentException e){throw invalid();}
    }
    static String actor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    static class Decode extends JsonDeserializer<ConferenceMoveInput>{
        @Override public ConferenceMoveInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT||p.nextToken()!=JsonToken.FIELD_NAME||
                !"expectedFingerprint".equals(p.currentName())||p.nextToken()!=JsonToken.VALUE_STRING)return bad(c);
            String value=p.getText();
            if(!value.matches("[0-9a-f]{64}")||p.nextToken()!=JsonToken.END_OBJECT||p.nextToken()!=null)return bad(c);
            return new ConferenceMoveInput(value);
        }
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ConferenceMoveInput.class,"Expected exact conference reschedule review");
        }
    }
}
record ConferenceMoveReview(UUID originalBookingId,MemberConferenceSlot source,MemberConferenceSlot target,
    String fingerprint,ConferenceMoveReceipt recordedReceipt){}
record ConferenceMoveReceipt(UUID originalBookingId,UUID destinationBookingId,MemberConferenceSlot source,MemberConferenceSlot target,
    boolean destinationCancelled){}
record ConferenceMoveResult(boolean created,ConferenceMoveReceipt receipt){}
