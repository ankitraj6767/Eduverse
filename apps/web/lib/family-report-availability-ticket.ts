import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {reportAvailabilityScope,type ReportAvailabilityScope} from './family-report-availability-contracts.ts';

const issuer='eduverse-web',audience='eduverse-family-report-availability-v1',ttl='8m';
const proof=z.object({session:z.string().regex(/^[a-f0-9]{64}$/),scope:reportAvailabilityScope});
export function reportAvailabilitySessionBinding(value:string){
  return createHash('sha256').update('eduverse-family-report-availability-cookie:v1\0').update(value).digest('hex');
}
export async function sealReportAvailability(key:Uint8Array,session:string,scope:ReportAvailabilityScope){
  return new EncryptJWT(proof.parse({session,scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openReportAvailability(key:Uint8Array,session:string,value:string){
  if(typeof value!=='string'||value.length>1500)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,requiredClaims:['iat','exp'],maxTokenAge:ttl,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM']});
    const parsed=proof.parse(payload);
    return parsed.session===session?parsed.scope:null;
  }catch{return null;}
}
