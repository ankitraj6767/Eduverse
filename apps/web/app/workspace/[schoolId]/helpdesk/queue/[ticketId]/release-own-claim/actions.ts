'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../../lib/auth';
import {ownClaimConfirmation,runOwnClaimRelease,type OwnClaimOutcome} from '../../../../../../../lib/helpdesk-own-claim-release-contracts';
import {openOwnClaimReleaseAttempt,claimOwnClaimRelease,finishOwnClaimRelease} from '../../../../../../../lib/helpdesk-own-claim-release-ticket';
import {currentOwnClaimManager,readExactOwnClaimReview,readRecordedOwnClaimRelease,submitOwnClaimRelease} from '../../../../../../../lib/helpdesk-own-claim-release-api';

export async function confirmOwnClaimRelease(raw:unknown):Promise<OwnClaimOutcome>{
  try{
    if((await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const input=ownClaimConfirmation.safeParse(raw);if(!input.success)return {kind:'stale'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const scope={school:input.data.school,ticket:input.data.ticket};
    const attempt=await openOwnClaimReleaseAttempt(key(),token,scope,input.data.review);
    if(!attempt)return {kind:'stale'};
    const review=attempt.review;
    return await runOwnClaimRelease(review,()=>readExactOwnClaimReview(token,review),
      ()=>readRecordedOwnClaimRelease(token,review),()=>submitOwnClaimRelease(token,review),
      async()=>await sessionToken()===token&&!!await currentOwnClaimManager(token,scope)&&await sessionToken()===token,
      ()=>claimOwnClaimRelease(token,attempt),()=>{finishOwnClaimRelease(token,attempt);});
  }catch{return {kind:'uncertain'};}
}
