import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {homeworkReviewScope,type HomeworkFeedback,type ReviewScope} from './homework-review-contracts';
const audience='homework-visibility-readback-v1',issuer='eduverse-web',ttl='5m';
const hex=z.string().regex(/^[a-f0-9]{64}$/);
const claims=z.strictObject({scope:homeworkReviewScope.strict(),student:z.uuid(),session:hex,
  revision:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),published:z.boolean(),digest:hex});
const session=(token:string)=>createHash('sha256').update(audience+':session\0').update(token).digest('hex');
const digest=(row:HomeworkFeedback)=>createHash('sha256').update(audience+':content\0')
  .update(JSON.stringify([row.submissionRevision,row.score,row.maxScore,row.comment,row.gradedAt])).digest('hex');
export async function sealHomeworkVisibility(key:Uint8Array,token:string,scope:ReviewScope,student:string,prior:HomeworkFeedback,published:boolean){
  const payload=claims.parse({scope,student,session:session(token),revision:prior.revision+1,published,digest:digest(prior)});
  if(prior.published===published)throw Error('Unchanged feedback visibility');
  return new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openHomeworkVisibility(key:Uint8Array,token:string,scope:ReviewScope,student:string,proof:string){
  if(typeof proof!=='string'||proof.length>1600||proof.length<80)return null;
  try{
    const {payload}=await jwtDecrypt(proof,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=claims.parse({scope:payload.scope,student:payload.student,session:payload.session,revision:payload.revision,published:payload.published,digest:payload.digest});
    if(data.student!==student||data.session!==session(token)||data.scope.schoolId!==scope.schoolId||data.scope.yearId!==scope.yearId||
       data.scope.classId!==scope.classId||data.scope.homeworkId!==scope.homeworkId)return null;
    return {revision:data.revision,published:data.published,digest:data.digest};
  }catch{return null;}
}
export function sameHomeworkVisibility(proof:{revision:number,published:boolean,digest:string},row:HomeworkFeedback|null){
  return row!==null&&row.revision===proof.revision&&row.published===proof.published&&digest(row)===proof.digest;
}
