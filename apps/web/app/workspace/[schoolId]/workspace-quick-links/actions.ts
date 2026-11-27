'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {getQuickLinkConfiguration,saveQuickLinkConfiguration} from '../../../../lib/workspace-quick-links-api';
import {matchesQuickLinkSave,quickLinkCodes,quickLinkSchool,sameQuickLinkOrder,WORKSPACE_QUICK_LINKS_CONFIGURE} from '../../../../lib/workspace-quick-links-contracts';
import {openQuickLinkReview} from '../../../../lib/workspace-quick-links-ticket';

export type QuickLinkSaveState={kind:'saved'|'reload'|'invalid'|'uncertain';message:string};
export async function saveReviewedQuickLinks(rawSchool:unknown,ticket:string,rawOrder:unknown,confirmed:boolean):Promise<QuickLinkSaveState>{
  const denied:QuickLinkSaveState={kind:'reload',message:'This school’s quick link configuration is not available. Nothing was sent.'};
  const stale:QuickLinkSaveState={kind:'reload',message:'The saved order changed. Reload and review the current configuration before saving again.'};
  if((await headers()).get('origin')!==appOrigin()||confirmed!==true)return denied;
  const school=quickLinkSchool.safeParse(rawSchool),links=quickLinkCodes.safeParse(rawOrder);
  if(!school.success)return denied;
  if(!links.success)return {kind:'invalid',message:'Choose up to four distinct school tools.'};
  let sent=false;
  try{
    const token=await sessionToken();
    if(!token)return denied;
    const ticketed=await openQuickLinkReview(key(),token,school.data,ticket);
    if(!ticketed)return denied;
    const member=(await memberships(token)).find((row)=>row.id===school.data);
    if(!member?.permissions.includes(WORKSPACE_QUICK_LINKS_CONFIGURE))return denied;
    const before=await getQuickLinkConfiguration(token,school.data);
    if(ticketed.expectedRevision!==before.revision)return stale;
    const input={expectedRevision:ticketed.expectedRevision,links:links.data};
    sent=true;
    const result=await saveQuickLinkConfiguration(token,school.data,input);
    if(!matchesQuickLinkSave(before,input,result))throw Error('Unexpected workspace quick link revision.');
    return {kind:'saved',message:sameQuickLinkOrder(before.links,result.links)
      ? 'The selected order was already saved. No change was needed.'
      : 'School quick link order saved. The existing tools and their permissions are unchanged.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return stale;
      if([400,401,403,404].includes(cause.status))return {...denied,message:'The quick link configuration was declined or is no longer available. Reload before continuing.'};
    }
    return sent?{kind:'uncertain',message:'We couldn’t confirm this save. Reload the configuration before making another change; nothing was retried.'}:denied;
  }
}
