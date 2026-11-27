'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {getOperationalChecklistCapabilities} from '../../../../../../lib/operational-checklist-capability-api';
import {operationalChecklistGrants} from '../../../../../../lib/operational-checklist-capability-contracts';
import {getOperationalChecklistDay,getOperationalChecklistTemplates,markOperationalChecklistItem,readChecklistDayIfOpened,startOperationalChecklistDay} from '../../../../../../lib/operational-checklist-day-api';
import {openOperationalChecklistDay} from '../../../../../../lib/operational-checklist-day-ticket';

export type ChecklistChangeResult={kind:'saved'|'update'|'unconfirmed';message:string};

export async function submitOperationalChecklistDay(ticket:string,confirmed:boolean):Promise<ChecklistChangeResult> {
  const update:ChecklistChangeResult={kind:'update',message:'The available routine or revision changed. Reload before reviewing another change.'};
  const denied:ChecklistChangeResult={kind:'update',message:'This change is not available for this current school day. No change was sent.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return denied;
  let started=false;
  try{
    const token=await sessionToken();
    if(!token)return denied;
    const exact=await openOperationalChecklistDay(key(),token,ticket);
    if(!exact)return denied;
    const {scope,choice}=exact;
    const school=(await memberships(token)).find((entry)=>entry.id===scope.school);
    if(!school)return denied;
    const capability=await getOperationalChecklistCapabilities(token,scope.school);
    const grants=operationalChecklistGrants(school.permissions,capability);
    if(!grants.canRead||!grants.canComplete||capability.schoolToday!==scope.day)return denied;

    if(choice.operation==='start'){
      if(await readChecklistDayIfOpened(token,scope))return update;
      const template=(await getOperationalChecklistTemplates(token,scope.school))
        .find(({kind})=>kind===scope.kind);
      if(!template||template.state!=='ACTIVE'||template.revision!==choice.revision)return update;
      started=true;
      const receipt=await startOperationalChecklistDay(token,scope,choice.revision);
      return {kind:'saved',message:receipt.state==='OPEN'
        ? 'The daily routine is open. Reload to read its current state.'
        : 'The daily routine is already closed. Reload to read its current state.'};
    }

    const view=await getOperationalChecklistDay(token,scope.school,scope.kind,scope.day);
    const item=view.items.find(({code})=>code===choice.code);
    if(!item||view.state!=='OPEN'||view.id!==choice.id||view.revision!==choice.revision||
      item.checked===(choice.state==='CHECKED'))return update;
    started=true;
    await markOperationalChecklistItem(token,scope,choice.id,choice.code,choice.state,choice.revision);
    return {kind:'saved',message:choice.state==='CHECKED'
      ? 'Check recorded. Reload to read the current routine.'
      : 'Check undone. Reload to read the current routine.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return update;
      if([400,401,403,404].includes(cause.status))return {...denied,message:'This change was declined or is no longer available. Reload the routine before continuing.'};
    }
    return started ? {kind:'unconfirmed',message:'We couldn’t confirm this change. Reload the exact routine to check its current state; nothing was retried.'} : denied;
  }
}
