'use server';

import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin,key,sessionToken } from '../../../../../lib/auth';
import { applyMemberEventReview,getMemberEventCaps } from '../../../../../lib/member-event-registration-api';
import { memberEventConfirm,memberEventUrl } from '../../../../../lib/member-event-registration-contracts';
import { openMemberEvent,sealMemberEvent } from '../../../../../lib/member-event-registration-ticket';

type Failure={kind:'denied'|'error';message:string};
export type EventSeatOutcome=Failure|{kind:'saved';message:string;url:string};
const denied=(message:string):Failure=>({kind:'denied',message});
const unavailable=()=>denied('This event or reviewed change is not available to the current learner account.');
export async function confirmOwnEventSeat(raw:unknown):Promise<EventSeatOutcome>{
  if((await headers()).get('origin')!==appOrigin())return denied('This request is not permitted.');
  const input=memberEventConfirm.safeParse(raw);
  if(!input.success)return denied('Open and confirm the exact event review first.');
  const {school,selection}=input.data;
  const token=await sessionToken();
  if(!token)return denied('Sign in again and reopen your calendar.');
  const view=await openMemberEvent(key(),token,school,selection);
  if(view?.kind!=='submit-register'&&view?.kind!=='submit-cancel')return unavailable();
  const register=view.kind==='submit-register';
  try{
    if(!(await memberships(token)).some(({id})=>id===school)||!(await getMemberEventCaps(token,school)).canRegisterSelf)return unavailable();
    // The exact backend POST/PUT independently re-proves active published-event scope, placement,
    // and original actor/link for replay or cancellation. Never infer success from the previous view.
    const outcome=await applyMemberEventReview(token,school,view);
    const url=memberEventUrl(school,await sealMemberEvent(key(),token,school,{kind:'self',event:view.event,range:view.range}));
    return {kind:'saved',url,message:register?outcome.replay
      ?'Original registration receipt confirmed. Check your current seat status.'
      :'Seat registration recorded.': 'Seat registration cancelled.'};
  }catch(error){
    if(error instanceof ApiError){
      if(error.status===401)return denied('Sign in again and reopen your calendar.');
      if([403,404].includes(error.status))return unavailable();
      if(error.status===409)return denied(register
        ?'The school did not accept this registration. Availability or eligibility may have changed. Check your current seat status.'
        :'This seat changed or can no longer be cancelled. Check your current seat status.');
      if(error.status===400)return denied('The school did not accept the reviewed change.');
    }
    return register?{kind:'error',message:'We could not verify registration. Retry this same review, not a duplicate.'}
      :denied('We could not verify cancellation. Check the current seat before trying again.');
  }
}
