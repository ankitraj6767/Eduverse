'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {confirmSubjectCreation,observeSubjectCreation,openSubjectCreation,parseSubjectCreation,reviewSubjectCreation,reviewedSubjectScope} from '../../../../../../lib/reviewed-academic-subject-creation';
export type SubjectReview=Awaited<ReturnType<typeof reviewSubjectCreation>>;
export type SubjectCreationResult={kind:'idle'|'unavailable'|'unknown'|'observed';message?:string}|{kind:'reviewed';review:SubjectReview};
const unavailable:SubjectCreationResult={kind:'unavailable',message:'The exact code and label could not be reviewed as unused. No creation was attempted.'};
const unknown:SubjectCreationResult={kind:'unknown',message:'The creation could not be confirmed. Check the exact current record without resending.'};
export async function reviewedSubjectAction(rawScope:unknown,rawTicket:unknown,operation:'review'|'confirm'|'check',form:FormData):Promise<SubjectCreationResult>{
 if((await headers()).get('origin')!==appOrigin())return operation==='review'?unavailable:unknown;
 const x=reviewedSubjectScope.safeParse(rawScope),token=await sessionToken();if(!x.success||!token)return operation==='review'?unavailable:unknown;
 const state=await openSubjectCreation(key(),token,x.data,rawTicket);if(!state||await sessionToken()!==token)return operation==='review'?unavailable:unknown;
 try{
  if(operation==='review'){
   const p=parseSubjectCreation(form);if(!p)return unavailable;
   const review=await reviewSubjectCreation(key(),token,x.data,p,state);
   return await sessionToken()===token?{kind:'reviewed',review}:unavailable;
  }
  if(state.kind!=='reviewed')return unknown;
  if(operation==='confirm'&&form.getAll('confirmed').length===1&&form.get('confirmed')==='yes')await confirmSubjectCreation(token,x.data,state);
  else if(operation==='check')await observeSubjectCreation(token,x.data,state);
  else return unknown;
  if(await sessionToken()!==token)return unknown;
  return {kind:'observed',message:'The exact configured subject code and label were observed. This does not establish who created the subject or which request created it.'};
 }catch{return operation==='review'?unavailable:unknown;}
}
