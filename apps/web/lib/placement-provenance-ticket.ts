import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {cursorSchema} from './contracts.ts';
import {placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts.ts';

const issuer='eduverse-web',audience='eduverse-placement-provenance-v1',ttl='8m';
// Navigation only: preserve the source roster cursor, not the separate placement candidate cursor.
// The destinations reauthorize the class or case; never carry a placement token.
const admissionOrigin=z.strictObject({caseId:z.uuid(),caseListAfter:z.uuid().optional()});
const envelope=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:placementProvenanceScope,
  admissionReturn:admissionOrigin.optional(),rosterAfter:cursorSchema.min(1).optional()});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');

export async function sealPlacementProvenance(key:Uint8Array,token:string,scope:PlacementProvenanceScope,
  admissionReturn?:z.input<typeof admissionOrigin>,rosterAfter?:string) {
  return new EncryptJWT(envelope.parse({actor:hash(token),scope,admissionReturn,rosterAfter})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openPlacementProvenance(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=envelope.parse(payload);
    if(result.actor!==hash(token)||result.scope.school!==school)return null;
    return {...result.scope,...(result.admissionReturn?{admissionReturn:result.admissionReturn}:{}),
      ...(result.rosterAfter?{rosterAfter:result.rosterAfter}:{})};
  }catch{return null;}
}
