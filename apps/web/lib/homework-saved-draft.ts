import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {homeworkSchema,homeworkScopeSchema,type HomeworkScope} from './homework-contracts';

const selection=z.string().min(30).max(1800), bits=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const sha=z.string().regex(/^[0-9a-f]{64}$/);
const claims=z.object({actor:sha,scope:homeworkScopeSchema,id:z.uuid(),basis:sha});
const issuer='eduverse-web',audience='eduverse-saved-homework-draft-v1',ttl='8m';
const digest=(s:string)=>createHash('sha256').update(s).digest('hex');
export const savedHomeworkQuery=z.strictObject({selection});
type HomeworkRow=z.output<typeof homeworkSchema>;

export function homeworkCursorBefore(target:string){
  // PostgreSQL 17.12 UUID order is unsigned lexicographic byte order. UUID
  // wire syntax accepts the whole 128-bit domain, not only record UUID variants.
  if(!bits.test(target))return null;
  const n=BigInt('0x'+target.replaceAll('-',''));
  if(n===0n)return null;
  const p=(n-1n).toString(16).padStart(32,'0');
  return [p.slice(0,8),p.slice(8,12),p.slice(12,16),p.slice(16,20),p.slice(20)].join('-');
}
export function immutableHomeworkBasis(value:HomeworkRow){
  return digest(JSON.stringify([value.id,value.termId,value.subjectId,value.title,value.instructions,value.dueOn]));
}
export function savedHomeworkPath(school:string,ticket:string){
  return '/workspace/'+z.uuid().parse(school)+'/homework/saved-draft?'+new URLSearchParams({selection:selection.parse(ticket)});
}
export async function sealSavedHomework(secret:Uint8Array,token:string,scope:HomeworkScope,item:HomeworkRow){
  if(item.published||item.revision!==0||!homeworkCursorBefore(item.id))return null;
  return new EncryptJWT(claims.parse({actor:digest(token),scope,id:item.id,basis:immutableHomeworkBasis(item)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt()
    .setExpirationTime(ttl).encrypt(secret);
}
export async function openSavedHomework(secret:Uint8Array,token:string,school:string,ticket:string){
  if(!selection.safeParse(ticket).success)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,secret,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const value=claims.parse(payload);
    return value.actor===digest(token)&&value.scope.schoolId===school&&homeworkCursorBefore(value.id)?value:null;
  }catch{return null;}
}
