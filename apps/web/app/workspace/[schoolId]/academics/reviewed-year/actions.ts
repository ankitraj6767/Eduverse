'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {confirmYearCreation,observeYearCreation,openYearCreation,parseYearCreation,reviewYearCreation,reviewedYearScope} from '../../../../../lib/reviewed-academic-year-creation';
export type YearReview=Awaited<ReturnType<typeof reviewYearCreation>>;
export type YearCreationResult={kind:'idle'|'unavailable'|'unknown'|'observed';message?:string}|{kind:'reviewed';review:YearReview};
const unavailable:YearCreationResult={kind:'unavailable',message:'The exact label and dates could not be reviewed as unused. No creation was attempted.'};
const unknown:YearCreationResult={kind:'unknown',message:'The creation could not be confirmed. Check the exact current record without resending.'};
export async function reviewedYearAction(rawScope:unknown,rawTicket:unknown,operation:'review'|'confirm'|'check',form:FormData):Promise<YearCreationResult>{
 if((await headers()).get('origin')!==appOrigin())return operation==='review'?unavailable:unknown;
 const x=reviewedYearScope.safeParse(rawScope),token=await sessionToken();if(!x.success||!token)return operation==='review'?unavailable:unknown;
 const state=await openYearCreation(key(),token,x.data,rawTicket);if(!state||await sessionToken()!==token)return operation==='review'?unavailable:unknown;
 try{
  if(operation==='review'){
   const p=parseYearCreation(form);if(!p)return unavailable;
   const review=await reviewYearCreation(key(),token,x.data,p,state);
   return await sessionToken()===token?{kind:'reviewed',review}:unavailable;
  }
  if(state.kind!=='reviewed')return unknown;
  if(operation==='confirm'&&form.getAll('confirmed').length===1&&form.get('confirmed')==='yes')await confirmYearCreation(token,x.data,state);
  else if(operation==='check')await observeYearCreation(token,x.data,state);
  else return unknown;
  if(await sessionToken()!==token)return unknown;
  return {kind:'observed',message:'The exact configured year label and dates were observed. This does not establish who created the year or which request created it.'};
 }catch{return operation==='review'?unavailable:unknown;}
}
