'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {verifyFacilityBooking} from '../../../../../lib/facility-time';
import {facilityMovePrepare,facilityMoveConfirm,facilityMovePath,runFacilityMove,type FacilityMoveOutcome} from '../../../../../lib/facility-reschedule-contracts';
import {openFacilityMove,sealFacilityMove,openFacilityMoveAttempt,facilityMoveEpochs,claimFacilityMove,finishFacilityMove} from '../../../../../lib/facility-reschedule-ticket';
import {currentFacilityMoveBooker,readFacilityMoveReview,readFacilityMoveReceipt,submitFacilityMove} from '../../../../../lib/facility-reschedule-api';

export async function prepareFacilityMove(raw:unknown):Promise<{kind:'ready';href:string}|{kind:'unavailable'}>{
  try{
    const input=facilityMovePrepare.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const value=await openFacilityMove(key(),token,input.data.school,input.data.selection);
    if(value?.kind!=='source')return {kind:'unavailable'};
    const current=await currentFacilityMoveBooker(token,value.scope);
    if(!current||current.caps.timezone!==input.data.timezone||
      !verifyFacilityBooking(input.data.startsAt,input.data.endsAt,current.caps.schoolToday,current.caps.timezone))return {kind:'unavailable'};
    const target={startsAt:input.data.startsAt,endsAt:input.data.endsAt,timezone:input.data.timezone};
    const epochs=facilityMoveEpochs(token,value.scope,target);
    if(!epochs)return {kind:'unavailable'};
    const review=await readFacilityMoveReview(token,value.scope,value.source,target);
    const after=await currentFacilityMoveBooker(token,value.scope);
    if(!after||after.caps.timezone!==target.timezone||token!==await sessionToken())return {kind:'unavailable'};
    const selection=await sealFacilityMove(key(),token,{kind:'review',scope:value.scope,review},epochs);
    return {kind:'ready',href:facilityMovePath(value.scope.school,selection)};
  }catch{return {kind:'unavailable'};}
}
export async function confirmFacilityMove(raw:unknown):Promise<FacilityMoveOutcome>{
  try{
    const input=facilityMoveConfirm.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const attempt=await openFacilityMoveAttempt(key(),token,input.data.school,input.data.selection);
    const value=attempt?.selection;
    if(!attempt||value?.kind!=='review')return {kind:'stale'};
    return await runFacilityMove(value.review,()=>readFacilityMoveReview(token,value.scope,value.review.source,value.review.target),
      ()=>readFacilityMoveReceipt(token,value.scope,value.review),()=>submitFacilityMove(token,value.scope,value.review),
      async()=>await sessionToken()===token&&!!await currentFacilityMoveBooker(token,value.scope)&&await sessionToken()===token,
      ()=>claimFacilityMove(token,attempt),()=>{finishFacilityMove(token,attempt);});
  }catch{return {kind:'uncertain'};}
}
