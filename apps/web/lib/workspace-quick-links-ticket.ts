import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {quickLinkReview,type QuickLinkReview} from './workspace-quick-links-contracts.ts';

const issuer='eduverse-web',audience='eduverse-workspace-quick-links-v1',ttl='9m';
const claims=z.object({fingerprint:z.string().regex(/^[0-9a-f]{64}$/),review:quickLinkReview});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealQuickLinkReview(key:Uint8Array,token:string,review:QuickLinkReview) {
  return new EncryptJWT(claims.parse({fingerprint:hash(token),review})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openQuickLinkReview(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1400)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=claims.parse(payload);
    return result.fingerprint===hash(token)&&result.review.school===school?result.review:null;
  }catch{return null;}
}
