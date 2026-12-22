import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {pipelineCopySelection,type PipelineCopySelection} from './reviewed-pipeline-copy-contracts.ts';
const issuer='eduverse-web',audience='eduverse-reviewed-admission-pipeline-copy-v1',ttl='10m';
const claims=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),selection:pipelineCopySelection});
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealPipelineCopy(key:Uint8Array,token:string,selection:PipelineCopySelection){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(claims.parse({binding:binding(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+600).encrypt(key);
}
export async function openPipelineCopy(key:Uint8Array,token:string,school:string,source:string,value:string){
  if(value.length>40_000)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    if(Object.keys(payload).sort().join(',')!=='aud,binding,exp,iat,iss,selection'||payload.iss!==issuer||payload.aud!==audience||
      !Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||typeof payload.iat!=='number'||typeof payload.exp!=='number'||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>600)return null;
    const data=claims.parse({binding:payload.binding,selection:payload.selection});
    return data.binding===binding(token)&&data.selection.scope.school===school&&data.selection.scope.source===source?data.selection:null;
  }catch{return null;}
}
