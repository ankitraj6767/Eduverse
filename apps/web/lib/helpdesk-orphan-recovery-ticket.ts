import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {helpdeskRecoveryReview,type HelpdeskRecoveryReview,type HelpdeskRecoveryScope} from './helpdesk-orphan-recovery-contracts.ts';

const issuer='eduverse-web',audience='eduverse-helpdesk-orphan-recovery-v1',ttl='7m';
const claims=z.object({fingerprint:z.string().regex(/^[a-f0-9]{64}$/),review:helpdeskRecoveryReview});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealHelpdeskRecovery(key:Uint8Array,token:string,review:HelpdeskRecoveryReview) {
  return new EncryptJWT(claims.parse({fingerprint:hash(token),review})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openHelpdeskRecovery(key:Uint8Array,token:string,scope:HelpdeskRecoveryScope,value:string) {
  if(typeof value!=='string'||value.length>1600)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload);
    return parsed.fingerprint===hash(token)&&parsed.review.school===scope.school&&parsed.review.ticket===scope.ticket
      ? parsed.review:null;
  }catch{return null;}
}
