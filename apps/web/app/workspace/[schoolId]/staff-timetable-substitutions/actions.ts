'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {createSubstitution,getSubstitutionActions,getSubstitutionCandidates,getSubstitutionContext,getSubstitutionRecord,moveSubstitution}
  from '../../../../lib/staff-substitution-api';
import {canUseSubstitutionTarget,sameSubstitutionContext,sameSubstitutionRecord,SUBSTITUTION_PAGE,substitutionCandidate,substitutionContext,
  substitutionLocation,substitutionOptionalCursor,substitutionRecord,substitutionTransition,type SubstitutionReceipt} from '../../../../lib/staff-substitution-contracts';
import {staffSubstitutionAccess} from './access';

export type SubstitutionSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:SubstitutionReceipt};
const invalid:SubstitutionSave={kind:'invalid',message:'Review and confirm one exact dated occurrence, chosen teacher and action.'};
const conflict:SubstitutionSave={kind:'stale',message:'The exact substitution is not available for this action. Eligibility, schedule, school closure, teacher availability or the reviewed revision may have changed. Recheck before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function failed(cause:unknown,writing:boolean):SubstitutionSave{
  if(cause instanceof ApiError){
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact dated occurrence, teacher or substitution is not available in your scope.'};
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing teacher cover.'};
    if(cause.status===409)return conflict;
    if(cause.status===400)return {kind:'invalid',message:'The occurrence is not a valid future coverage date or its school-local hours cannot be used.'};
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify the exact substitution before trying again. No automatic retry was made.'}:
    {kind:'invalid',message:'Reviewed details could not be rechecked. Nothing was submitted.'};
}
export async function draftTeacherSubstitution(rawScope:unknown,rawContext:unknown,rawCandidate:unknown,rawAfter:unknown,form:FormData):Promise<SubstitutionSave>{
  if(!await confirmed(form))return invalid;
  const scope=substitutionLocation.safeParse(rawScope),prior=substitutionContext.safeParse(rawContext),
    candidate=substitutionCandidate.safeParse(rawCandidate),after=substitutionOptionalCursor.safeParse(rawAfter);
  if(!scope.success||!prior.success||!candidate.success||!after.success||scope.data.date!==prior.data.coverOn)return invalid;
  const access=await staffSubstitutionAccess(scope.data.school,'canDraft');
  try{
    const fresh=await getSubstitutionContext(access.token,scope.data);
    if(!fresh.canDraftHere||!sameSubstitutionContext(fresh,prior.data))return conflict;
    const choices=(await getSubstitutionCandidates(access.token,scope.data,after.data)).slice(0,SUBSTITUTION_PAGE);
    if(!choices.some(row=>row.id===candidate.data.id&&row.label===candidate.data.label))return conflict;
  }catch(cause){return failed(cause,false);}
  try{
    const receipt=await createSubstitution(access.token,scope.data,candidate.data.id);
    return {kind:'saved',message:'Substitution proposed. The candidate has not been assigned.',receipt};
  }catch(cause){return failed(cause,true);}
}
export async function reviewTeacherSubstitution(rawScope:unknown,rawContext:unknown,rawRecord:unknown,form:FormData):Promise<SubstitutionSave>{
  if(!await confirmed(form))return invalid;
  const scope=substitutionLocation.safeParse(rawScope),context=substitutionContext.safeParse(rawContext),prior=substitutionRecord.safeParse(rawRecord);
  if(!scope.success||!context.success||!prior.success||scope.data.date!==prior.data.coverOn||scope.data.date!==context.data.coverOn)return invalid;
  const input=substitutionTransition.safeParse({state:form.get('target'),expectedRevision:prior.data.revision});
  if(!input.success)return invalid;
  const access=await staffSubstitutionAccess(scope.data.school,'canRead');
  if(!canUseSubstitutionTarget(access.grants,prior.data,input.data.state,{canAssign:true,canCancel:true}))return invalid;
  try{
    const [fresh,current]=await Promise.all([
      getSubstitutionContext(access.token,scope.data),getSubstitutionRecord(access.token,scope.data,prior.data.id),
    ]);
    if(!sameSubstitutionContext(fresh,context.data)||!sameSubstitutionRecord(current,prior.data))return conflict;
    const flags=await getSubstitutionActions(access.token,scope.data,current.id);
    if(!canUseSubstitutionTarget(access.grants,current,input.data.state,flags))return conflict;
  }catch(cause){return failed(cause,false);}
  try{
    const receipt=await moveSubstitution(access.token,scope.data,prior.data.id,input.data);
    return {kind:'saved',message:receipt.state==='ASSIGNED'?'Reviewed teacher assigned to this occurrence only. No notice was sent.':
      'Substitution cancelled. The base timetable has not changed. No notice was sent.',receipt};
  }catch(cause){return failed(cause,true);}
}
