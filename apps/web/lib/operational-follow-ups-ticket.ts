import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {followUpsSchool,followUpSelection,type FollowUpSelection} from './operational-follow-ups-contracts.ts';

const issuer='eduverse-web',audience='eduverse-own-operational-follow-ups-v1',ttl='9m';
const claims=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),school:followUpsSchool,selection:followUpSelection});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealOwnFollowUp(key:Uint8Array,token:string,school:string,selection:FollowUpSelection) {
  return new EncryptJWT(claims.parse({actor:hash(token),school,selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openOwnFollowUp(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1700)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload);
    return parsed.actor===hash(token)&&parsed.school===school?parsed.selection:null;
  }catch{return null;}
}
