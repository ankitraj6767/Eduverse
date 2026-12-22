package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@JsonDeserialize(using=OwnerRotationInput.Decode.class)
record OwnerRotationInput(UUID operationId,OffsetDateTime expectedExpiresAt,String expectedState,
        @NotBlank @Email @Size(max=254) String email) {
    static UUID id(String raw) {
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
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    @Override public String toString(){return "OwnerRotationInput[recipient=REDACTED]";}
    static class Decode extends JsonDeserializer<OwnerRotationInput>{
        @Override public OwnerRotationInput deserialize(JsonParser p,DeserializationContext context)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return malformed(context);
            var fields=new HashMap<String,String>();
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||fields.size()>=4)return malformed(context);
                String key=p.currentName();
                if(fields.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return malformed(context);
                fields.put(key,p.getText());
            }
            if(!fields.keySet().equals(Set.of("operationId","expectedExpiresAt","expectedState","email"))||p.nextToken()!=null)
                return malformed(context);
            String email=fields.get("email"),expires=fields.get("expectedExpiresAt"),state=fields.get("expectedState");
            if(email.length()>254||email.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE)||
                expires.length()>40||!Set.of("PENDING","EXPIRED").contains(state))return malformed(context);
            try{return new OwnerRotationInput(id(fields.get("operationId")),OffsetDateTime.parse(expires),state,email);}
            catch(java.time.DateTimeException invalid){return malformed(context);}
        }
        private static <T>T malformed(DeserializationContext context)throws IOException{
            return context.reportInputMismatch(OwnerRotationInput.class,"Expected exact reviewed bootstrap rotation");
        }
    }
}
record BootstrapRotationRow(UUID id,UUID bootstrapOwnerRoleId,OffsetDateTime redeemedAt,OffsetDateTime revokedAt,OffsetDateTime expiresAt,boolean expired){}
record BootstrapRotationReview(UUID priorInvitationId,OffsetDateTime expiresAt,String state){}
record BootstrapRotationReceipt(UUID priorInvitationId,UUID operationId,UUID replacementInvitationId,OffsetDateTime expiresAt,String replacementState){}
