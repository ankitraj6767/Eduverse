'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {confirmGroupCreation,openGroupCreation,parseGroupCreation,recoverGroupCreation,reviewGroupCreation,reviewedGroupScope} from '../../../../../../lib/reviewed-subject-group-creation';
export type GroupReviewResult=Awaited<ReturnType<typeof reviewGroupCreation>>;
export type GroupCreationResult={kind:'idle'|'unavailable'|'unknown'|'observed';message?:string}|{kind:'reviewed';review:GroupReviewResult};
const unavailable:GroupCreationResult={kind:'unavailable',message:'The exact new subject group could not be reviewed. Check the current year, code and subjects. No creation was attempted.'};
const unknown:GroupCreationResult={kind:'unknown',message:'Creation could not be confirmed. Check the exact current record without resubmitting.'};
export async function reviewedGroupAction(rawScope:unknown,rawTicket:unknown,operation:'review'|'confirm'|'check',form:FormData):Promise<GroupCreationResult>{
 if((await headers()).get('origin')!==appOrigin())return operation==='review'?unavailable:unknown;
 const x=reviewedGroupScope.safeParse(rawScope),token=await sessionToken();if(!x.success||!token)return operation==='review'?unavailable:unknown;
 const state=await openGroupCreation(key(),token,x.data,rawTicket);
 if(!state||await sessionToken()!==token)return operation==='review'?unavailable:unknown;
 try{
  if(operation==='review'){
   const p=parseGroupCreation(form);if(!p)return unavailable;
   const review=await reviewGroupCreation(key(),token,x.data,p,state);
   return await sessionToken()===token?{kind:'reviewed',review}:unavailable;
  }
  if(state.kind!=='reviewed')return unknown;
  if(operation==='confirm'&&form.getAll('confirmed').length===1&&form.get('confirmed')==='yes')await confirmGroupCreation(token,x.data,state);
  else if(operation==='check')await recoverGroupCreation(token,x.data,state);
  else return unknown;
  if(await sessionToken()!==token)return unknown;
  return {kind:'observed',message:'The exact active group at revision 1 with the reviewed ordered subjects was observed. This check does not attribute a creation to any particular request.'};
 }catch{return operation==='review'?unavailable:unknown;}
}
