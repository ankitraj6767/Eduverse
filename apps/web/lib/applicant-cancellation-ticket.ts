import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {applicantCancellationSelection,type ApplicantCancellationSelection} from './applicant-cancellation-contracts.ts';

const issuer='eduverse-web',audience='eduverse-original-application-cancellation-v1',ttl='6m';
const claims=z.object({actor:z.string().regex(/^[a-f0-9]{64}$/),selected:applicantCancellationSelection});
const fingerprint=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealApplicantCancellation(key:Uint8Array,token:string,selected:ApplicantCancellationSelection){
  return new EncryptJWT(claims.parse({actor:fingerprint(token),selected})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openApplicantCancellation(key:Uint8Array,token:string,value:string){
  if(typeof value!=='string'||value.length>1500)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,requiredClaims:['iat','exp'],maxTokenAge:ttl,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM']});
    const parsed=claims.parse(payload);
    return parsed.actor===fingerprint(token)?parsed.selected:null;
  }catch{return null;}
}
