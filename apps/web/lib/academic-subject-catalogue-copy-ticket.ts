import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {catalogueCopyEnvelope,type CatalogueCopyEnvelope,type CatalogueCopyScope} from './academic-subject-catalogue-copy-contracts.ts';

const issuer='eduverse-web',audience='eduverse-exact-subject-catalogue-copy-v1',ttl='10m';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.strictObject({envelope:catalogueCopyEnvelope,binding:z.string().regex(/^[a-f0-9]{64}$/)});
export async function sealCatalogueCopy(key:Uint8Array,token:string,envelope:CatalogueCopyEnvelope){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(claims.parse({envelope,binding:binding(token)})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+600).encrypt(key);
}
export async function openCatalogueCopy(key:Uint8Array,token:string,scope:CatalogueCopyScope,raw:unknown){
  if(typeof raw!=='string'||raw.length>480_000)return null;
  try{
    const {payload,protectedHeader}=await jwtDecrypt(raw,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM')return null;
    if(Object.keys(payload).sort().join(',')!=='aud,binding,envelope,exp,iat,iss'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>600)return null;
    const data=claims.parse({envelope:payload.envelope,binding:payload.binding}),s=data.envelope.scope;
    return data.binding===binding(token)&&s.school===scope.school&&s.sourceYearId===scope.sourceYearId&&s.targetYearId===scope.targetYearId?
      data.envelope:null;
  }catch{return null;}
}
