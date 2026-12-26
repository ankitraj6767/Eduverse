import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {admissionReturnScope} from './admission-contracts.ts';
import {cursorSchema} from './contracts.ts';
import {placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts.ts';

const issuer='eduverse-web',audience='eduverse-placement-provenance-v1',ttl='8m';
// Navigation only: preserve the source roster cursor, not the separate placement candidate cursor.
// The destinations reauthorize the class or case; never carry a placement token.
const envelope=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:placementProvenanceScope,
  admissionReturn:admissionReturnScope.optional(),rosterAfter:cursorSchema.min(1).optional()});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');

export async function sealPlacementProvenance(key:Uint8Array,token:string,scope:PlacementProvenanceScope,
  admissionReturn?:z.input<typeof admissionReturnScope>,rosterAfter?:string) {
  return new EncryptJWT(envelope.parse({actor:hash(token),scope,admissionReturn,rosterAfter})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openPlacementProvenanceWithExpiry(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=envelope.parse(payload);
    if(result.actor!==hash(token)||result.scope.school!==school)return null;
    if(typeof payload.exp!=='number'||!Number.isSafeInteger(payload.exp)||payload.exp<=0||
      typeof payload.iat!=='number'||!Number.isSafeInteger(payload.iat)||payload.iat<=0)return null;
    return {selection:{...result.scope,...(result.admissionReturn?{admissionReturn:result.admissionReturn}:{}),
      ...(result.rosterAfter?{rosterAfter:result.rosterAfter}:{})},expiresAt:Math.min(payload.exp,payload.iat+480)*1000};
  }catch{return null;}
}

export async function openPlacementProvenance(key:Uint8Array,token:string,school:string,value:string) {
  return (await openPlacementProvenanceWithExpiry(key,token,school,value))?.selection??null;
}
