'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {changeOwnFollowUp,createOwnFollowUp,getOwnFollowUpCapability,readExactOwnFollowUp} from '../../../../lib/operational-follow-ups-api';
import {followUpChoice,followUpsSchool,ownFollowUpsPath,permittedFollowUpDueOn,sameFollowUpClock,STAFF_FOLLOWUPS_OWN} from '../../../../lib/operational-follow-ups-contracts';
import {openOwnFollowUp,sealOwnFollowUp} from '../../../../lib/operational-follow-ups-ticket';

export type OwnFollowUpOutcome={kind:'saved'|'stale'|'invalid'|'uncertain';message:string;href?:string};

export async function submitOwnFollowUp(rawSchool:unknown,ticket:string,input:unknown,confirmed:boolean):Promise<OwnFollowUpOutcome>{
  const unavailable:OwnFollowUpOutcome={kind:'stale',message:'This exact review is no longer available. Nothing was sent.'};
  const stale:OwnFollowUpOutcome={kind:'stale',message:'The reviewed date, timezone or item changed. Reload this follow-up before reviewing a new action.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return unavailable;
  const school=followUpsSchool.safeParse(rawSchool);
  if(!school.success)return unavailable;
  let sent=false;
  try{
    const token=await sessionToken();
    if(!token)return unavailable;
    const review=await openOwnFollowUp(key(),token,school.data,ticket);
    if(!review||(review.screen!=='create-review'&&review.screen!=='transition-review'))return unavailable;
    const account=(await memberships(token)).find(({id})=>id===school.data);
    if(!account?.permissions.includes(STAFF_FOLLOWUPS_OWN))return unavailable;
    const cap=await getOwnFollowUpCapability(token,school.data);
    if(review.screen==='create-review'){
      const choice=followUpChoice.safeParse(input);
      if(!choice.success||!permittedFollowUpDueOn(choice.data.dueOn,review.capability))
        return {kind:'invalid',message:'Choose a supported kind, priority and date inside the reviewed school window.'};
      if(!sameFollowUpClock(review.capability,cap))return stale;
      sent=true;
      const result=await createOwnFollowUp(token,school.data,{...choice.data,operationId:review.operationId,
        expectedSchoolDay:review.capability.schoolToday,expectedTimezone:review.capability.timezone});
      return {kind:'saved',message:result.replay?'This exact follow-up was already recorded.':'Follow-up added to your private list.',
        href:ownFollowUpsPath(school.data,await sealOwnFollowUp(key(),token,school.data,{screen:'detail',id:result.row.id}))};
    }

    if(input!==null)return unavailable;
    const current=await readExactOwnFollowUp(token,school.data,review.id);
    if(current.state!=='OPEN'||current.revision!==review.change.expectedRevision)return stale;
    sent=true;
    await changeOwnFollowUp(token,school.data,review.id,review.change);
    return {kind:'saved',message:review.change.state==='COMPLETED'
      ? 'Marked complete in your list. This is not a record of completed physical work.'
      : 'Dismissed from your open list.',
      href:ownFollowUpsPath(school.data,await sealOwnFollowUp(key(),token,school.data,{screen:'detail',id:review.id}))};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return stale;
      if([400,401,403,404].includes(cause.status))return {kind:'stale',message:'This reviewed action was declined or is no longer available. Reload the list before continuing.'};
    }
    return sent?{kind:'uncertain',message:'We couldn’t confirm this change. Reload your private list or exact item to check; nothing was retried.'}:unavailable;
  }
}
