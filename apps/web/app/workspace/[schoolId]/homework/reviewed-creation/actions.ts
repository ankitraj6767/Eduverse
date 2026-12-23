'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {exactHomeworkScopeSchema,type HomeworkScope} from '../../../../../lib/homework-contracts';
import {openHomeworkCreation,parseHomeworkCreationIntent,reviewHomeworkCreation,confirmHomeworkCreation,recoverHomeworkCreation} from '../../../../../lib/reviewed-homework-creation';
export type ReviewedHomeworkResult=
 | {kind:'idle'|'unavailable'|'unconfirmed'|'recorded'}
 | {kind:'reviewed';ticket:string;term:string;subject:string;title:string;instructions:string;dueOn:string};
export async function reviewHomework(scope:HomeworkScope,ticket:string,form:FormData):Promise<ReviewedHomeworkResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!exactHomeworkScopeSchema.safeParse(scope).success)return {kind:'unavailable'};
  const token=await sessionToken();if(!token)return {kind:'unavailable'};
  const p=parseHomeworkCreationIntent(form);if(!p)return {kind:'unavailable'};
  const initial=await openHomeworkCreation(key(),token,scope,ticket);if(!initial||initial.kind!=='initial')return {kind:'unavailable'};
  const result=await reviewHomeworkCreation(key(),token,scope,p,initial);
  return await sessionToken()===token?{kind:'reviewed',...result}:{kind:'unavailable'};
 }catch{return {kind:'unavailable'};}
}
export async function confirmHomework(scope:HomeworkScope,ticket:string,form:FormData):Promise<ReviewedHomeworkResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!exactHomeworkScopeSchema.safeParse(scope).success||
    form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return {kind:'unconfirmed'};
  const token=await sessionToken();if(!token)return {kind:'unconfirmed'};
  const reviewed=await openHomeworkCreation(key(),token,scope,ticket);if(!reviewed||reviewed.kind!=='reviewed')return {kind:'unconfirmed'};
  await confirmHomeworkCreation(token,scope,reviewed);
  return await sessionToken()===token?{kind:'recorded'}:{kind:'unconfirmed'};
 }catch{return {kind:'unconfirmed'};}
}
export async function checkHomework(scope:HomeworkScope,ticket:string):Promise<ReviewedHomeworkResult>{
 try{
  if((await headers()).get('origin')!==appOrigin()||!exactHomeworkScopeSchema.safeParse(scope).success)return {kind:'unconfirmed'};
  const token=await sessionToken();if(!token)return {kind:'unconfirmed'};
  const reviewed=await openHomeworkCreation(key(),token,scope,ticket);if(!reviewed||reviewed.kind!=='reviewed')return {kind:'unconfirmed'};
  await recoverHomeworkCreation(token,scope,reviewed);return await sessionToken()===token?{kind:'recorded'}:{kind:'unconfirmed'};
 }catch{return {kind:'unconfirmed'};}
}
