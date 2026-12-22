import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {learnerApplyReview,type LearnerApplyReview} from './academic-rollover-apply-contracts.ts';
import type {LearnerReviewScope} from './academic-rollover-learner-review-contracts.ts';

const issuer='eduverse-web',audience='eduverse-exact-learner-rollover-apply';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({review:learnerApplyReview,binding:z.string().regex(/^[a-f0-9]{64}$/)});
export async function sealLearnerApplyReview(key:Uint8Array,token:string,review:LearnerApplyReview){
  const data=claims.parse({review,binding:binding(token)});
  return new EncryptJWT(data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('5m').encrypt(key);
}
export async function openLearnerApplyReview(key:Uint8Array,token:string,scope:LearnerReviewScope,raw:string){
  if(typeof raw!=='string'||raw.length>4096)return null;
  try{
    const {payload}=await jwtDecrypt(raw,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'5m'});
    const data=claims.parse(payload),s=data.review.scope;
    return data.binding===binding(token)&&s.school===scope.school&&s.sourceYearId===scope.sourceYearId&&
      s.sourceClassId===scope.sourceClassId&&s.targetYearId===scope.targetYearId&&s.targetClassId===scope.targetClassId?data.review:null;
  }catch{return null;}
}
