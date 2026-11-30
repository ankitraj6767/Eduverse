import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {transportId} from './transport-staff-contracts.ts';
import {transportSupervisorSubject} from './transport-supervisor-contracts.ts';

const issuer='eduverse-web';
type Purpose='locate'|'revoke';
const audience=(purpose:Purpose)=>'eduverse-transport-supervisor-'+purpose;
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const reviewSchema=z.strictObject({
  school:transportId,route:transportId,after:transportId.optional(), grant:transportId,subject:transportSupervisorSubject,
});
type Review=z.input<typeof reviewSchema>;
const claims=z.object({review:reviewSchema,binding:z.string().regex(/^[a-f0-9]{64}$/)});

export async function sealTransportSupervisorReview(key:Uint8Array,token:string,review:Review,purpose:Purpose) {
  const data=claims.parse({review,binding:binding(token)});
  return new EncryptJWT(data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience(purpose)).setIssuedAt().setExpirationTime('10m').encrypt(key);
}

export async function openTransportSupervisorReview(key:Uint8Array,token:string,raw:string,school:string,route:string,purpose:Purpose) {
  if(raw.length>4096)return null;
  try{
    const {payload}=await jwtDecrypt(raw,key,{issuer,audience:audience(purpose),keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const data=claims.parse(payload);
    return data.binding===binding(token)&&data.review.school===school&&data.review.route===route?data.review:null;
  }catch{return null;}
}
