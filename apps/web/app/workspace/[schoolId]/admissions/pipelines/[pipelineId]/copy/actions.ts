'use server';

import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../../lib/auth';
import {pipelineCopyPrepare,pipelineCopyConfirm,pipelineCopyCheck,pipelineCopyManualCheck,pipelineSourceFingerprint,pipelineCopyOperation,
  runPipelineCopy,verifyPipelineCopyReceipt,type PipelineCopyOutcome,type PipelineCopyReview} from '../../../../../../../lib/reviewed-pipeline-copy-contracts';
import {sealPipelineCopy,openPipelineCopy} from '../../../../../../../lib/reviewed-pipeline-copy-ticket';
import {currentPipelineConfigurer,pipelineConfigurerActor,readExactPipelineSource,readReviewedPipelineCopy,readPipelineCopyReceipt,submitPipelineCopy}
  from '../../../../../../../lib/reviewed-pipeline-copy-api';

async function authorized(token:string,school:string){
  return token===await sessionToken()&&!!await currentPipelineConfigurer(token,school)&&token===await sessionToken();
}
async function exactSession(school:string){
  if((await headers()).get('origin')!==appOrigin())return null;
  const token=await sessionToken();
  if(!token||!await authorized(token,school))return null;
  const actor=pipelineConfigurerActor(token);
  return actor?{token,actor}:null;
}
export async function preparePipelineCopy(raw:unknown):Promise<{kind:'ready';review:PipelineCopyReview;selection:string}|{kind:'unavailable'}>{
  try{
    const input=pipelineCopyPrepare.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const {scope,label}=input.data,session=await exactSession(scope.school);if(!session)return {kind:'unavailable'};
    const source=await readExactPipelineSource(session.token,scope);
    if(!await authorized(session.token,scope.school))return {kind:'unavailable'};
    const review=await readReviewedPipelineCopy(session.token,scope,session.actor,source,label);
    if(!await authorized(session.token,scope.school))return {kind:'unavailable'};
    const selection=await sealPipelineCopy(key(),session.token,{scope,review});
    return {kind:'ready',review,selection};
  }catch{return {kind:'unavailable'};}
}
export async function confirmPipelineCopy(raw:unknown):Promise<PipelineCopyOutcome>{
  try{
    const input=pipelineCopyConfirm.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const session=await exactSession(input.data.school);if(!session)return {kind:'unavailable'};
    const value=await openPipelineCopy(key(),session.token,input.data.school,input.data.source,input.data.selection);if(!value)return {kind:'stale'};
    const {scope,review}=value;
    return await runPipelineCopy(value,session.actor,async()=>{
        const source=await readExactPipelineSource(session.token,scope);
        return readReviewedPipelineCopy(session.token,scope,session.actor,source,review.newLabel);
      },()=>readPipelineCopyReceipt(session.token,scope,session.actor,review),()=>submitPipelineCopy(session.token,scope,review),
      ()=>authorized(session.token,scope.school));
  }catch{return {kind:'uncertain'};}
}
export async function checkPipelineCopy(raw:unknown):Promise<PipelineCopyOutcome>{
  try{
    const input=pipelineCopyCheck.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const session=await exactSession(input.data.school);if(!session)return {kind:'unavailable'};
    const value=await openPipelineCopy(key(),session.token,input.data.school,input.data.source,input.data.selection);if(!value)return {kind:'unavailable'};
    const {scope,review}=value,wire=await readPipelineCopyReceipt(session.token,scope,session.actor,review);
    if(wire===null||!await authorized(session.token,scope.school))return {kind:'uncertain'};
    return {kind:'recorded',receipt:verifyPipelineCopyReceipt(wire,scope,session.actor,review)};
  }catch{return {kind:'uncertain'};}
}
export async function checkKnownPipelineCopy(raw:unknown):Promise<PipelineCopyOutcome>{
  try{
    const input=pipelineCopyManualCheck.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const {scope,label,operation}=input.data,session=await exactSession(scope.school);if(!session)return {kind:'unavailable'};
    // Read-only reconstruction for a previously held exact operation. No
    // review POST or copy POST is sent from this manual history action.
    const source=await readExactPipelineSource(session.token,scope);
    const sourceFingerprint=pipelineSourceFingerprint(session.actor,scope,source);
    if(source.label===label||pipelineCopyOperation(session.actor,scope,sourceFingerprint,label)!==operation||
        !await authorized(session.token,scope.school))return {kind:'unavailable'};
    const review={source,newLabel:label,sourceFingerprint,operationId:operation};
    const wire=await readPipelineCopyReceipt(session.token,scope,session.actor,review);
    if(wire===null||!await authorized(session.token,scope.school))return {kind:'uncertain'};
    return {kind:'recorded',receipt:verifyPipelineCopyReceipt(wire,scope,session.actor,review)};
  }catch{return {kind:'uncertain'};}
}
