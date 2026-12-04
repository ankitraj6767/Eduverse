'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {closeChecklistDay,retireChecklistTemplate,writeChecklistTemplate} from '../../../../lib/operational-checklist-admin-api';
import {checklistAdminConfiguration,checklistAdminDayScope,checklistAdminKnownRevision,checklistAdminRevision,checklistAdminTemplateScope,
  isClosableChecklistDay,sameChecklistCodes,sameChecklistDay,sameChecklistTemplate} from '../../../../lib/operational-checklist-admin-contracts';
import {getOperationalChecklistDay,getCompleteOperationalChecklistTemplates} from '../../../../lib/operational-checklist-day-api';
import {operationalChecklistDay,operationalChecklistReceipt,operationalChecklistTemplate} from '../../../../lib/operational-checklist-day-contracts';
import type {z} from 'zod';
import {checklistAdminAccess} from './access';

export type ChecklistAdminSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:z.output<typeof operationalChecklistReceipt>};
const invalid:ChecklistAdminSave={kind:'invalid',message:'Review and confirm the exact routine, version and current revision.'};
const stale:ChecklistAdminSave={kind:'stale',message:'The routine, checklist state or current school date changed, or this exact action is no longer permitted. Reload and review before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function problem(cause:unknown,writing:boolean):ChecklistAdminSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing this routine.'};
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact routine is not available to this signed-in account.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return invalid;
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify the exact routine before trying again; no retry was made.'}:
    {kind:'invalid',message:'The routine could not be rechecked. Nothing was submitted.'};
}
export async function configureReviewedChecklist(rawScope:unknown,rawBefore:unknown,rawManifest:unknown,form:FormData):Promise<ChecklistAdminSave>{
  if(!await confirmed(form))return invalid;
  const scope=checklistAdminTemplateScope.safeParse(rawScope),before=operationalChecklistTemplate.nullable().safeParse(rawBefore);
  const revision=checklistAdminKnownRevision.safeParse(form.get('expectedRevision'));
  if(!scope.success||!before.success||!revision.success)return invalid;
  const input=checklistAdminConfiguration.safeParse({expectedRevision:revision.data,itemCodes:rawManifest});
  if(!input.success)return invalid;
  const access=await checklistAdminAccess(scope.data.school,'canConfigure');
  const prior=before.data;
  if(prior&&(!access.grants.canRead||prior.kind!==scope.data.kind||prior.state!=='ACTIVE'||
     prior.revision!==revision.data||sameChecklistCodes(prior.itemCodes,input.data.itemCodes)))return invalid;
  if(access.grants.canRead){
    if(!prior&&revision.data!==0)return invalid;
    try{
      const current=(await getCompleteOperationalChecklistTemplates(access.token,scope.data.school)).find(row=>row.kind===scope.data.kind);
      if(prior?(!current||!sameChecklistTemplate(prior,current)):!!current)return stale;
    }catch(cause){return problem(cause,false);}
  }
  try{
    const receipt=await writeChecklistTemplate(access.token,scope.data,input.data);
    if(prior&&receipt.id!==prior.id)throw Error('Unexpected exact checklist template');
    return {kind:'saved',receipt,message:receipt.revision===input.data.expectedRevision?
      'The same ordered routine was already saved. The template version did not change.':
      'Reviewed routine template saved. Previously opened daily checklists keep their original version.'};
  }catch(cause){return problem(cause,true);}
}
export async function retireReviewedChecklist(rawScope:unknown,rawPrior:unknown,form:FormData):Promise<ChecklistAdminSave>{
  if(!await confirmed(form))return invalid;
  const scope=checklistAdminTemplateScope.safeParse(rawScope),prior=operationalChecklistTemplate.safeParse(rawPrior);
  if(!scope.success||!prior.success||scope.data.kind!==prior.data.kind||prior.data.state!=='ACTIVE')return invalid;
  const revision=checklistAdminRevision.safeParse({expectedRevision:prior.data.revision});
  if(!revision.success)return invalid;
  const access=await checklistAdminAccess(scope.data.school,'canConfigure');
  if(!access.grants.canRead)return invalid;
  try{
    const current=(await getCompleteOperationalChecklistTemplates(access.token,scope.data.school)).find(row=>row.kind===scope.data.kind);
    if(!current||!sameChecklistTemplate(current,prior.data))return stale;
  }catch(cause){return problem(cause,false);}
  try{
    const receipt=await retireChecklistTemplate(access.token,scope.data,revision.data);
    if(receipt.id!==prior.data.id)throw Error('Unexpected exact retired template');
    return {kind:'saved',receipt,message:'Routine template retired. New days cannot open for it. Existing days and versions are unchanged.'};
  }catch(cause){return problem(cause,true);}
}
export async function closeReviewedChecklist(rawScope:unknown,rawPrior:unknown,form:FormData):Promise<ChecklistAdminSave>{
  if(!await confirmed(form))return invalid;
  const scope=checklistAdminDayScope.safeParse(rawScope),prior=operationalChecklistDay.safeParse(rawPrior);
  if(!scope.success||!prior.success||scope.data.kind!==prior.data.kind||scope.data.day!==prior.data.day)return invalid;
  const revision=checklistAdminRevision.safeParse({expectedRevision:prior.data.revision});
  if(!revision.success)return invalid;
  const access=await checklistAdminAccess(scope.data.school,'canClose');
  if(!access.grants.canRead)return invalid;
  if(!isClosableChecklistDay(prior.data,access.caps.schoolToday))return stale;
  try{
    const exact=await getOperationalChecklistDay(access.token,scope.data.school,scope.data.kind,scope.data.day);
    if(!isClosableChecklistDay(exact,access.caps.schoolToday)||!sameChecklistDay(exact,prior.data))return stale;
  }catch(cause){return problem(cause,false);}
  try{
    const receipt=await closeChecklistDay(access.token,scope.data,revision.data);
    if(receipt.id!==prior.data.id)throw Error('Unexpected exact closed run');
    return {kind:'saved',receipt,message:'Today’s reviewed checklist closed permanently. No notice was sent. This is not safety certification.'};
  }catch(cause){return problem(cause,true);}
}
