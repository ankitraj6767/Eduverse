'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {moveConfirmation,runConferenceMove,type MoveOutcome} from '../../../../../lib/conference-reschedule-contracts';
import {openConferenceMove,claimConferenceMove,finishConferenceMove} from '../../../../../lib/conference-reschedule-ticket';
import {currentConferenceGuardian,readConferenceMove,submitConferenceMove} from '../../../../../lib/conference-reschedule-api';

export async function confirmReviewedConferenceMove(untrusted:unknown):Promise<MoveOutcome>{
  try{
    if((await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const input=moveConfirmation.safeParse(untrusted);if(!input.success)return {kind:'stale'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const value=await openConferenceMove(key(),token,input.data.school,input.data.ticket);
    if(value?.kind!=='review')return {kind:'stale'};
    return runConferenceMove(value.review,()=>readConferenceMove(token,value.scope,value.review.target.id),
      ()=>submitConferenceMove(token,value.scope,value.review),async()=>
        await sessionToken()===token&&!!await currentConferenceGuardian(token,value.scope)&&await sessionToken()===token,
      ()=>claimConferenceMove(token,value),()=>{finishConferenceMove(token,value);});
  }catch{return {kind:'uncertain'};}
}
