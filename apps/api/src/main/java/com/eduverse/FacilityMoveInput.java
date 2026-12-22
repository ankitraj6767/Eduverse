package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.util.MultiValueMap;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=FacilityMoveInput.Decode.class)
record FacilityMoveInput(OffsetDateTime startsAt,OffsetDateTime endsAt,String timezone,String expectedFingerprint){
    static FacilityMoveInput parse(String starts,String ends,String timezone,String fingerprint){
        if(timezone==null||!timezone.matches("[A-Za-z0-9_+./:-]{1,64}")||fingerprint==null||!fingerprint.matches("[a-f0-9]{64}"))
            throw SchoolFacilityService.invalid();
        // New moves separately compare the reviewed timezone to the locked
        // current school zone. Historical receipt recovery does not reinterpret
        // the recorded interval through changing timezone rules.
        return new FacilityMoveInput(FacilityInput.parseOffset(starts),FacilityInput.parseOffset(ends),timezone,fingerprint);
    }
    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw SchoolFacilityService.invalid();
        try{var id=UUID.fromString(raw);if(!id.toString().equals(raw)||(id.getMostSignificantBits()==0&&id.getLeastSignificantBits()==0))
            throw SchoolFacilityService.invalid();return id;}
        catch(IllegalArgumentException bad){throw SchoolFacilityService.invalid();}
    }
    static String actor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    static String one(MultiValueMap<String,String> query,String key){
        var values=query.get(key);
        if(values==null||values.size()!=1||values.getFirst()==null)throw SchoolFacilityService.invalid();
        return values.getFirst();
    }
    static class Decode extends JsonDeserializer<FacilityMoveInput>{
        @Override public FacilityMoveInput deserialize(JsonParser p,DeserializationContext context)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return invalid(context);
            var fields=new HashMap<String,String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||fields.size()>=4)return invalid(context);
                String key=p.currentName();
                if(fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return invalid(context);
                fields.put(key,p.getText());
            }
            if(!fields.keySet().equals(Set.of("startsAt","endsAt","timezone","expectedFingerprint"))||p.nextToken()!=null)return invalid(context);
            return parse(fields.get("startsAt"),fields.get("endsAt"),fields.get("timezone"),fields.get("expectedFingerprint"));
        }
        private static <T>T invalid(DeserializationContext c)throws IOException{return c.reportInputMismatch(FacilityMoveInput.class,"Expected exact reviewed facility replacement");}
    }
}
record FacilityMoveInterval(String startsAt,String endsAt,String timezone){}
record FacilityMoveReview(UUID originalReservationId,long reviewedOriginalRevision,FacilityMoveInterval source,FacilityMoveInterval target,String fingerprint){}
record FacilityMoveReceipt(UUID originalReservationId,UUID destinationReservationId,FacilityMoveInterval source,FacilityMoveInterval target,
    boolean destinationCancelled){}
record FacilityMoveResult(boolean created,FacilityMoveReceipt receipt){}
