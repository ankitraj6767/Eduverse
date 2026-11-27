'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {academicYearSchema} from '../../../../lib/contracts';
import {getSubjectGroupCatalog,optionalSubjectGroup,retireSubjectGroup,saveSubjectGroup} from '../../../../lib/subject-group-api';
import {projectOrderedSubjects,sameOrderedSubjects,sameReviewedCatalogSubjects,sameSubjectGroup,subjectGroupDetail,subjectGroupEdit,
  subjectGroupExactScope,subjectGroupRetire,subjectGroupReviewedChoices,type SubjectGroupHeader} from '../../../../lib/subject-group-contracts';
import {subjectGroupYearAccess} from './access';

export type SubjectGroupSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:SubjectGroupHeader};
const invalid:SubjectGroupSave={kind:'invalid',message:'Review the exact academic year, group code, current revision and ordered same-year subjects.'};
const stale:SubjectGroupSave={kind:'stale',message:'This group code, revision or academic catalog changed. Reload and review the exact group before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function failed(cause:unknown,writing:boolean):SubjectGroupSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing subject groups.'};
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact subject group or one of its subjects is no longer available in this school year.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return invalid;
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify this exact group before attempting again. No retry was made.'}:
    {kind:'invalid',message:'The exact group or subject selection could not be rechecked. Nothing was submitted.'};
}
function yearUnchanged(a:ReturnType<typeof academicYearSchema.parse>,b:ReturnType<typeof academicYearSchema.parse>){
  return a.id===b.id&&a.label===b.label&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn;
}
export async function saveReviewedSubjectGroup(rawScope:unknown,rawYear:unknown,rawBefore:unknown,rawChoices:unknown,form:FormData):Promise<SubjectGroupSave>{
  if(!await confirmed(form))return invalid;
  const scope=subjectGroupExactScope.safeParse(rawScope),year=academicYearSchema.safeParse(rawYear),
    prior=subjectGroupDetail.nullable().safeParse(rawBefore),choices=subjectGroupReviewedChoices.safeParse(rawChoices);
  if(!scope.success||!year.success||!prior.success||!choices.success||year.data.id!==scope.data.yearId)return invalid;
  const previous=prior.data;
  const input=subjectGroupEdit.safeParse({expectedRevision:previous?.revision??0,label:form.get('label'),subjectIds:choices.data.map(row=>row.id)});
  if(!input.success||previous&&(previous.code!==scope.data.groupCode||previous.state!=='ACTIVE'||
    previous.label===input.data.label&&sameOrderedSubjects(previous.subjects.map(row=>row.id),input.data.subjectIds)))return invalid;
  const access=await subjectGroupYearAccess(scope.data.schoolId,scope.data.yearId,true);
  if(!yearUnchanged(year.data,access.year))return stale;
  try{
    const exact=await optionalSubjectGroup(access.token,scope.data);
    if(previous?(!exact||!sameSubjectGroup(exact,previous)):!!exact)return stale;
    const catalog=await getSubjectGroupCatalog(access.token,{schoolId:scope.data.schoolId,yearId:scope.data.yearId});
    const latest=projectOrderedSubjects(catalog,input.data.subjectIds);
    if(!latest||!sameReviewedCatalogSubjects(latest,choices.data))return stale;
  }catch(cause){return failed(cause,false);}
  try{
    const receipt=await saveSubjectGroup(access.token,scope.data,input.data);
    return {kind:'saved',receipt,message:'Reviewed subject group saved. The subject catalog and teaching or enrollment records did not change.'};
  }catch(cause){return failed(cause,true);}
}
export async function retireReviewedSubjectGroup(rawScope:unknown,rawYear:unknown,rawBefore:unknown,form:FormData):Promise<SubjectGroupSave>{
  if(!await confirmed(form))return invalid;
  const scope=subjectGroupExactScope.safeParse(rawScope),year=academicYearSchema.safeParse(rawYear),prior=subjectGroupDetail.safeParse(rawBefore);
  if(!scope.success||!year.success||!prior.success||year.data.id!==scope.data.yearId||prior.data.state!=='ACTIVE'||
    prior.data.code!==scope.data.groupCode)return invalid;
  const input=subjectGroupRetire.safeParse({expectedRevision:prior.data.revision});
  if(!input.success)return invalid;
  const access=await subjectGroupYearAccess(scope.data.schoolId,scope.data.yearId,true);
  if(!yearUnchanged(year.data,access.year))return stale;
  try{
    const exact=await optionalSubjectGroup(access.token,scope.data);
    if(!exact||!sameSubjectGroup(exact,prior.data))return stale;
  }catch(cause){return failed(cause,false);}
  try{
    const receipt=await retireSubjectGroup(access.token,scope.data,input.data);
    if(receipt.label!==prior.data.label)throw Error('Unexpected retired subject group');
    return {kind:'saved',receipt,message:'Subject group retired permanently. Its reviewed list stays visible, but this code cannot be reused in the same year.'};
  }catch(cause){return failed(cause,true);}
}
