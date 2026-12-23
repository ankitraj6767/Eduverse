'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {confirmTermCreation,observeTermCreation,openTermCreation,parseTermCreation,reviewTermCreation,reviewedTermScope} from '../../../../../../lib/reviewed-academic-term-creation';
export type TermReview=Awaited<ReturnType<typeof reviewTermCreation>>;
export type TermCreationResult={kind:'idle'|'unavailable'|'unknown'|'observed';message?:string}|{kind:'reviewed';review:TermReview};
const unavailable:TermCreationResult={kind:'unavailable',message:'The exact label and dates could not be reviewed as unused. No creation was attempted.'};
const unknown:TermCreationResult={kind:'unknown',message:'The creation could not be confirmed. Check the exact current record without resending.'};
export async function reviewedTermAction(rawScope:unknown,rawTicket:unknown,operation:'review'|'confirm'|'check',form:FormData):Promise<TermCreationResult>{
 if((await headers()).get('origin')!==appOrigin())return operation==='review'?unavailable:unknown;
 const x=reviewedTermScope.safeParse(rawScope),token=await sessionToken();if(!x.success||!token)return operation==='review'?unavailable:unknown;
 const state=await openTermCreation(key(),token,x.data,rawTicket);if(!state||await sessionToken()!==token)return operation==='review'?unavailable:unknown;
 try{
  if(operation==='review'){
   const p=parseTermCreation(form);if(!p)return unavailable;
   const review=await reviewTermCreation(key(),token,x.data,p,state);
   return await sessionToken()===token?{kind:'reviewed',review}:unavailable;
  }
  if(state.kind!=='reviewed')return unknown;
  if(operation==='confirm'&&form.getAll('confirmed').length===1&&form.get('confirmed')==='yes')await confirmTermCreation(token,x.data,state);
  else if(operation==='check')await observeTermCreation(token,x.data,state);
  else return unknown;
  if(await sessionToken()!==token)return unknown;
  return {kind:'observed',message:'The exact configured term label and dates were observed. This does not establish who created the term or which request created it.'};
 }catch{return operation==='review'?unavailable:unknown;}
}
