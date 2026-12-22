'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {proposeReplacement,confirmReplacement,checkReplacement,knownReplacement,knownFromReview,runReplacement,
  verifyReplacementReceipt,replacementId,type ReplacementReview,type ReplacementOutcome} from '../../../../../../lib/reviewed-exam-replacement-contracts';
import {sealExamReplacement,openExamReplacement} from '../../../../../../lib/reviewed-exam-replacement-ticket';
import {currentExamManager,examReplacementActor,readExamReplacementReview,readExamReplacementReceipt,submitExamReplacement} from '../../../../../../lib/reviewed-exam-replacement-api';
async function authorized(token:string,school:string){
  return token===await sessionToken()&&!!await currentExamManager(token,school)&&token===await sessionToken();
}
async function exactSession(school:string){
  if((await headers()).get('origin')!==appOrigin())return null;
  const token=await sessionToken();if(!token||!await authorized(token,school))return null;
  const actor=examReplacementActor(token);return actor?{token,actor}:null;
}
export async function prepareExamReplacement(raw:unknown):Promise<{kind:'ready';review:ReplacementReview;selection:string}|{kind:'unavailable'}>{
  try{
    const p=proposeReplacement.safeParse(raw);if(!p.success)return {kind:'unavailable'};
    const {scope,target}=p.data,s=await exactSession(scope.school);if(!s)return {kind:'unavailable'};
    const review=await readExamReplacementReview(s.token,scope,s.actor,target);
    if(!await authorized(s.token,scope.school))return {kind:'unavailable'};
    return {kind:'ready',review,selection:await sealExamReplacement(key(),s.token,{scope,review})};
  }catch{return {kind:'unavailable'};}
}
export async function confirmExamReplacement(raw:unknown):Promise<ReplacementOutcome>{
  try{
    const p=confirmReplacement.safeParse(raw);if(!p.success)return {kind:'unavailable'};
    const s=await exactSession(p.data.school);if(!s)return {kind:'unavailable'};
    const selection=await openExamReplacement(key(),s.token,p.data.school,p.data.original,p.data.selection);if(!selection)return {kind:'stale'};
    const {scope,review}=selection,known=knownFromReview(scope,review);
    return runReplacement(selection,s.actor,()=>readExamReplacementReview(s.token,scope,s.actor,review.target),
      ()=>readExamReplacementReceipt(s.token,known,s.actor,review),()=>submitExamReplacement(s.token,known),()=>authorized(s.token,scope.school));
  }catch{return {kind:'uncertain'};}
}
export async function checkExamReplacement(raw:unknown):Promise<ReplacementOutcome>{
  try{
    const p=checkReplacement.safeParse(raw);if(!p.success)return {kind:'unavailable'};
    const s=await exactSession(p.data.school);if(!s)return {kind:'unavailable'};
    const selection=await openExamReplacement(key(),s.token,p.data.school,p.data.original,p.data.selection);if(!selection)return {kind:'unavailable'};
    const {scope,review}=selection,known=knownFromReview(scope,review);
    const r=await readExamReplacementReceipt(s.token,known,s.actor,review);
    return r&&await authorized(s.token,scope.school)?{kind:'recorded',receipt:verifyReplacementReceipt(r,known,s.actor,review)}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
export async function checkKnownExamReplacement(raw:unknown):Promise<ReplacementOutcome>{
  try{
    const p=knownReplacement.safeParse(raw);if(!p.success)return {kind:'unavailable'};
    const known=p.data,s=await exactSession(known.scope.school);if(!s)return {kind:'unavailable'};
    if(known.operationId!==replacementId('operation',s.actor,known.scope,known.fingerprint))return {kind:'unavailable'};
    const r=await readExamReplacementReceipt(s.token,known,s.actor);
    return r&&await authorized(s.token,known.scope.school)?{kind:'recorded',receipt:verifyReplacementReceipt(r,known,s.actor)}:{kind:'uncertain'};
  }catch{return {kind:'uncertain'};}
}
