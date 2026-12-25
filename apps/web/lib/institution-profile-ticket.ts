import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {profileSelection,type ProfileSelection} from './institution-profile-contracts';
const issuer='eduverse-web',audience='eduverse-institution-profile-v1';
const claims=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),selection:profileSelection});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealProfileReview(key:Uint8Array,token:string,selection:ProfileSelection){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(claims.parse({binding:binding(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+600).encrypt(key);
}
export async function openProfileReview(key:Uint8Array,token:string,school:string,value:string){
  if(value.length>5000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    if(Object.keys(payload).sort().join(',')!=='aud,binding,exp,iat,iss,selection'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>600)return null;
    const data=claims.parse({binding:payload.binding,selection:payload.selection});
    return data.binding===binding(token)&&data.selection.before.schoolId===school?data.selection:null;
  }catch{return null;}
}
