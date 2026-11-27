'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../../lib/auth';
import {staffHelpdeskCapabilities} from '../../../../../../../lib/staff-helpdesk-api';
import {helpdeskGrants} from '../../../../../../../lib/staff-helpdesk-contracts';
import {getExactHelpdeskRecovery,returnOrphanHelpdeskClaim} from '../../../../../../../lib/helpdesk-orphan-recovery-api';
import {canReadHelpdeskRecovery,helpdeskRecoveryScope,matchesHelpdeskRecoveryContext} from '../../../../../../../lib/helpdesk-orphan-recovery-contracts';
import {openHelpdeskRecovery} from '../../../../../../../lib/helpdesk-orphan-recovery-ticket';

export type HelpdeskRecoveryOutcome={kind:'saved'|'review'|'uncertain';message:string};

export async function submitHelpdeskRecovery(rawScope:unknown,ticket:string,confirmed:boolean):Promise<HelpdeskRecoveryOutcome>{
  const denied:HelpdeskRecoveryOutcome={kind:'review',message:'This exact return is not available. No change was sent.'};
  const stale:HelpdeskRecoveryOutcome={kind:'review',message:'The revision or eligibility changed. Reopen the exact ticket before reviewing this action again.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return denied;
  const scope=helpdeskRecoveryScope.safeParse(rawScope);
  if(!scope.success)return denied;
  let sent=false;
  try{
    const token=await sessionToken();
    if(!token)return denied;
    const reviewed=await openHelpdeskRecovery(key(),token,scope.data,ticket);
    if(!reviewed)return denied;
    const member=(await memberships(token)).find(({id})=>id===scope.data.school);
    if(!member||!canReadHelpdeskRecovery(member.permissions))return denied;
    const caps=await staffHelpdeskCapabilities(token,scope.data.school);
    if(!helpdeskGrants(caps,member.permissions).canRead)return denied;
    const current=await getExactHelpdeskRecovery(token,scope.data);
    if(!matchesHelpdeskRecoveryContext(current,reviewed.revision))return stale;
    sent=true;
    await returnOrphanHelpdeskClaim(token,reviewed);
    return {kind:'saved',message:'Ticket returned to the open queue without an assignee. No message was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return stale;
      if([400,401,403,404].includes(cause.status))return {kind:'review',message:'This return was declined or is no longer available. Reopen the exact ticket before continuing.'};
    }
    return sent?{kind:'uncertain',message:'We couldn’t confirm the return. Reopen the exact ticket to check; nothing was retried.'}:denied;
  }
}
