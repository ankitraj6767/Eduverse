'use server';

import {randomUUID} from 'node:crypto';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {ownerRotationPrepare,ownerRotationConfirm,ownerRotationRecovery,runOwnerRotation,
  type OwnerRotationReview,type OwnerRotationOutcome,type OwnerRotationRecovery} from '../../../../../lib/reviewed-owner-rotation-contracts';
import {sealOwnerRotation,openOwnerRotationAttempt,ownerRotationEpoch,claimOwnerRotation,finishOwnerRotation} from '../../../../../lib/reviewed-owner-rotation-ticket';
import {currentRotationOperator,rotationActor,readOwnerRotationReview,readOwnerRotationReceipt,submitOwnerRotation} from '../../../../../lib/reviewed-owner-rotation-api';

type Ready={kind:'ready';selection:string;review:OwnerRotationReview;scope:OwnerRotationRecovery;email:string};
async function exactSession(){
  if((await headers()).get('origin')!==appOrigin())return null;
  const token=await sessionToken();
  if(!token||!await currentRotationOperator(token))return null;
  const actor=rotationActor(token);
  return actor&&token===await sessionToken()?{actor,token}:null;
}
async function authorized(token:string){return token===await sessionToken()&&await currentRotationOperator(token)&&token===await sessionToken();}

export async function prepareOwnerRotation(raw:unknown):Promise<Ready|{kind:'unavailable'}>{
  try{
    const input=ownerRotationPrepare.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const session=await exactSession();if(!session)return {kind:'unavailable'};
    const scope={school:input.data.school,prior:input.data.prior};
    const epoch=ownerRotationEpoch(session.token,scope.school);
    if(!epoch)return {kind:'unavailable'};
    const review=await readOwnerRotationReview(session.token,scope);
    if(!await authorized(session.token))return {kind:'unavailable'};
    const operation=randomUUID();
    const selection=await sealOwnerRotation(key(),session.token,{scope,review,operation,email:input.data.email},epoch);
    return {kind:'ready',selection,review,scope:{...scope,operation},email:input.data.email};
  }catch{return {kind:'unavailable'};}
}
export async function confirmOwnerRotation(raw:unknown):Promise<OwnerRotationOutcome>{
  try{
    const input=ownerRotationConfirm.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const session=await exactSession();if(!session)return {kind:'unavailable'};
    const attempt=await openOwnerRotationAttempt(key(),session.token,input.data.selection);
    if(!attempt)return {kind:'stale'};
    const value=attempt.selection;
    return await runOwnerRotation(value,session.actor,
      ()=>readOwnerRotationReview(session.token,value.scope),
      ()=>readOwnerRotationReceipt(session.token,value.scope,value.operation,session.actor),
      ()=>submitOwnerRotation(session.token,value),
      ()=>authorized(session.token),()=>claimOwnerRotation(session.token,attempt),
      ()=>{finishOwnerRotation(session.token,value.scope,value.operation);});
  }catch{return {kind:'uncertain'};}
}
export async function checkOwnerRotation(raw:unknown):Promise<OwnerRotationOutcome>{
  try{
    const input=ownerRotationRecovery.safeParse(raw);if(!input.success)return {kind:'unavailable'};
    const session=await exactSession();if(!session)return {kind:'unavailable'};
    const scope={school:input.data.school,prior:input.data.prior};
    const receipt=await readOwnerRotationReceipt(session.token,scope,input.data.operation,session.actor);
    if(!receipt||!await authorized(session.token))return {kind:'uncertain'};
    finishOwnerRotation(session.token,scope,input.data.operation);
    return {kind:'recorded',receipt};
  }catch{return {kind:'uncertain'};}
}
