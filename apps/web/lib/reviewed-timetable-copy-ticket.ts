import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {reviewEnvelope,type ReviewEnvelope} from './reviewed-timetable-copy-contracts.ts';

const issuer='eduverse-web',audience='eduverse-timetable-copy-v1',ttl='10m';
const data=z.object({actor:z.string().regex(/^[a-f0-9]{64}$/),review:reviewEnvelope});
const actor=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealCopyReview(key:Uint8Array,token:string,review:ReviewEnvelope){
  return new EncryptJWT(data.parse({actor:actor(token),review})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openCopyReview(key:Uint8Array,token:string,school:string,value:unknown){
  if(typeof value!=='string'||value.length>45000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=data.parse(payload);
    return parsed.actor===actor(token)&&parsed.review.scope.school===school?parsed.review:null;
  }catch{return null;}
}
