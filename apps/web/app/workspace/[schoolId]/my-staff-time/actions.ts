'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../lib/api';
import {appOrigin,key} from '../../../../lib/auth';
import {ownStaffTimeCapability,recordOwnStaffTime} from '../../../../lib/my-staff-time-api';
import {STAFF_TIME_SELF,staffTimeLocalClock} from '../../../../lib/my-staff-time-contracts';
import {ownStaffTimeSession} from '../../../../lib/my-staff-time-session';
import {openOwnStaffTime} from '../../../../lib/my-staff-time-ticket';

export type StaffTimeOutcome={kind:'saved';message:string}|{kind:'stopped'|'uncertain';message:string};

export async function submitOwnStaffTime(ticket:string,confirmed:boolean):Promise<StaffTimeOutcome> {
  const stopped:StaffTimeOutcome={kind:'stopped',message:'This review is no longer available in the current signed-in session. Nothing new was sent.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return stopped;
  let dispatched=false;
  try{
    const session=await ownStaffTimeSession();
    if(!session)return stopped;
    const attempt=await openOwnStaffTime(key(),session.binding,ticket);
    if(!attempt)return stopped;
    const school=(await memberships(session.token)).find(({id})=>id===attempt.school);
    if(!school?.permissions.includes(STAFF_TIME_SELF))return stopped;
    const capability=await ownStaffTimeCapability(session.token,attempt.school);
    if(capability.schoolToday!==attempt.day||capability.timezone!==attempt.timezone)return {
      kind:'stopped',message:'The school date or timezone changed. This action was not sent. Open your exact earlier date to check its recorded state.',
    };
    dispatched=true;
    const {receipt,replay}=await recordOwnStaffTime(session.token,attempt);
    const label=attempt.action==='CHECK_IN'?'Check-in':'Check-out';
    const at=staffTimeLocalClock(receipt.occurredAt,attempt.timezone);
    return {kind:'saved',message:label+(replay?' was already recorded at ':' recorded at ')+at+
      ' ('+attempt.timezone+'). Reload to see your current recorded state.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return {kind:'stopped',message:'The school date, timezone, or current record no longer allows this review. No new time was recorded by this request.'};
      if([400,401,403,404].includes(cause.status))return stopped;
    }
    return dispatched?{kind:'uncertain',message:'We couldn’t confirm this action. Check your current record, or review an exact retry of this same action.'}:stopped;
  }
}
