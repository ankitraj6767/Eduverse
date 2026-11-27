'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {changeGraduation,draftGraduation,getExactGraduation,getGraduationActions,getGraduationCapabilities,getGraduationContext} from '../../../../../../lib/graduation-api';
import {graduationGrants,graduationPath,graduationScope,sameGraduationClock} from '../../../../../../lib/graduation-contracts';
import {openGraduation,sealGraduation} from '../../../../../../lib/graduation-ticket';

export type GraduationOutcome={kind:'saved';message:string;href?:string}|
  {kind:'unconfirmed'|'reload';message:string};

export async function submitReviewedGraduation(rawScope:unknown,ticket:string,confirmed:boolean):Promise<GraduationOutcome> {
  const invalid:GraduationOutcome={kind:'reload',message:'This school record or review is no longer available. No change was sent.'};
  const retry:GraduationOutcome={kind:'reload',message:'The date, placement, revision or authority changed. Reload the exact record before reviewing a new action.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return invalid;
  const result=graduationScope.safeParse(rawScope);
  if(!result.success)return invalid;
  const scope=result.data;
  let dispatched=false;
  try{
    const token=await sessionToken();
    if(!token)return invalid;
    const action=await openGraduation(key(),token,scope,ticket);
    if(!action||action.kind==='placement'||action.kind==='record')return invalid;
    const school=(await memberships(token)).find((entry)=>entry.id===scope.schoolId);
    if(!school)return invalid;
    const caps=await getGraduationCapabilities(token,scope.schoolId);
    const grants=graduationGrants(school.permissions,caps);
    if(action.kind==='draft'){
      if(!grants.canDraft)return invalid;
      const exact=await getGraduationContext(token,scope,action.source);
      if(!sameGraduationClock(action.clock,exact))return retry;
      dispatched=true;
      const saved=await draftGraduation(token,scope,action.source,action.clock);
      const href=grants.canRead?graduationPath(scope,await sealGraduation(key(),token,scope,{kind:'record',id:saved.id})):undefined;
      return {kind:'saved',message:'Private graduation draft recorded. It is not released and did not change enrollment or placement.',href};
    }

    if(!grants.canRead||(!grants.canDraft&&!grants.canRelease)||(action.kind==='release'&&!grants.canRelease))return invalid;
    const saved=await getExactGraduation(token,scope,action.id);
    if(saved.state!=='DRAFT'||saved.revision!==action.revision)return retry;
    const permitted=await getGraduationActions(token,scope,action.id);
    if(action.kind==='release'?(!permitted.canRelease||!sameGraduationClock(action.clock,permitted)):!permitted.canCancel)return retry;
    dispatched=true;
    await changeGraduation(token,scope,action.id,action.kind==='release'
      ? {operation:'release',expectedRevision:action.revision,clock:action.clock}
      : {operation:'cancel',expectedRevision:action.revision});
    return {kind:'saved',message:action.kind==='release'
      ? 'The dated graduation record was released internally. It did not change enrollment or placement.'
      : 'The graduation draft was cancelled. It did not change enrollment or placement.',
      href:graduationPath(scope,await sealGraduation(key(),token,scope,{kind:'record',id:action.id}))};
  }catch(cause){
    if(cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status))
      return {kind:'reload',message:'The date, placement, revision or authority changed, or this action was declined. Reload the exact record before reviewing a new action.'};
    return dispatched?{kind:'unconfirmed',message:'We couldn’t confirm this change. Reload the exact record before taking another action; nothing was retried.'}:invalid;
  }
}
