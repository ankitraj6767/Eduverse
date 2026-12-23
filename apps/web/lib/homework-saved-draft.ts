import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {homeworkSchema,exactHomeworkScopeSchema,exactHomeworkIdSchema,type HomeworkScope} from './homework-contracts';

const selection=z.string().min(30).max(1800);
const sha=z.string().length(64).regex(/^[0-9a-f]{64}$/);
const claims=z.strictObject({actor:sha,scope:exactHomeworkScopeSchema,id:exactHomeworkIdSchema,basis:sha});
const issuer='eduverse-web',audience='eduverse-saved-homework-draft-v1',ttl='8m';
const digest=(s:string)=>createHash('sha256').update(s).digest('hex');
export const savedHomeworkQuery=z.strictObject({selection});
type HomeworkRow=z.output<typeof homeworkSchema>;

export function immutableHomeworkBasis(value:HomeworkRow){
  return digest(JSON.stringify([value.id,value.termId,value.subjectId,value.subjectLabel,value.title,value.instructions,value.dueOn]));
}
export function savedHomeworkPath(school:string,ticket:string){
  return '/workspace/'+z.uuid().parse(school)+'/homework/saved-draft?'+new URLSearchParams({selection:selection.parse(ticket)});
}
export async function sealSavedHomework(secret:Uint8Array,token:string,scope:HomeworkScope,item:HomeworkRow){
  if(item.published||item.revision!==0||!exactHomeworkIdSchema.safeParse(item.id).success)return null;
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(claims.parse({actor:digest(token),scope,id:item.id,basis:immutableHomeworkBasis(item)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt(now)
    .setExpirationTime(now+480).encrypt(secret);
}
export async function openSavedHomework(secret:Uint8Array,token:string,school:string,ticket:string){
  if(!selection.safeParse(ticket).success)return null;
  try{
    const {payload,protectedHeader}=await jwtDecrypt(ticket,secret,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
      Object.keys(payload).sort().join(',')!=='actor,aud,basis,exp,iat,id,iss,scope'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>480)return null;
    const value=claims.parse({actor:payload.actor,scope:payload.scope,id:payload.id,basis:payload.basis});
    return value.actor===digest(token)&&value.scope.schoolId===school?value:null;
  }catch{return null;}
}
