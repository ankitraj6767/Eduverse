'use server';

import {headers} from 'next/headers';
import {revalidatePath} from 'next/cache';
import {response} from '../../../../../../lib/api';
import {z} from 'zod';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {membershipSchema} from '../../../../../../lib/contracts';
import {exactPipelineCopyGraph} from '../../../../../../lib/reviewed-pipeline-copy-contracts';
import {readPipelineCopyPrivateWire} from '../../../../../../lib/reviewed-pipeline-copy-wire';
import {reviewedFormFields,reviewedFormSchool,type ReviewedFormBasis} from '../../../../../../lib/reviewed-admission-form-draft-contracts';
import {sealReviewedForm,openReviewedForm,claimReviewedForm,finishReviewedForm,runReviewedForm} from '../../../../../../lib/reviewed-admission-form-draft';

const unavailable={kind:'unavailable' as const,message:'The exact school, pipeline or current configuration authority could not be verified. No creation was sent.'};
type Review={kind:'reviewed';basis:ReviewedFormBasis;selection:string}|typeof unavailable;
async function currentMember(token:string,school:string){
  if(await sessionToken()!==token)return null;
  const rows=z.array(membershipSchema.extend({permissions:z.array(z.string().max(80))}).strict()).max(500)
    .parse(await readPipelineCopyPrivateWire(await response('/api/v1/me/schools',token),[200],true));
  if(await sessionToken()!==token||rows.some(row=>!reviewedFormSchool.safeParse(row.id).success)||
    new Set(rows.map(row=>row.id)).size!==rows.length)return null;
  const row=rows.find(row=>row.id===school);
  return row?.permissions.includes('admissions.configure')&&new Set(row.permissions).size===row.permissions.length?row:null;
}
async function exactPipeline(token:string,school:string,id:string){
  const found=exactPipelineCopyGraph.parse(await readPipelineCopyPrivateWire(await response('/api/v1/schools/'+school+'/admission-pipelines/'+id,token),[200],true));
  return found.id===id&&found.stages.filter(stage=>stage.entryPoint).length===1?found:null;
}
async function currentBasis(token:string,basis:ReviewedFormBasis){
  const before=await currentMember(token,basis.school);
  if(!before||before.slug!==basis.slug||before.displayName!==basis.displayName)return false;
  const definition=await exactPipeline(token,basis.school,basis.fields.pipelineId);
  if(!definition||definition.label!==basis.pipelineLabel)return false;
  const after=await currentMember(token,basis.school);
  return !!after&&after.slug===basis.slug&&after.displayName===basis.displayName&&await sessionToken()===token;
}
export async function reviewClosedAdmissionForm(rawSchool:string,raw:unknown):Promise<Review>{
  try{
    if((await headers()).get('origin')!==appOrigin())return unavailable;
    const school=reviewedFormSchool.parse(rawSchool),fields=reviewedFormFields.parse(raw),token=await sessionToken();
    if(!token)return unavailable;
    const member=await currentMember(token,school);if(!member)return unavailable;
    const definition=await exactPipeline(token,school,fields.pipelineId);if(!definition)return unavailable;
    const basis={school,slug:member.slug,displayName:member.displayName,pipelineLabel:definition.label,fields};
    if(!await currentBasis(token,basis))return unavailable;
    const selection=await sealReviewedForm(key(),token,basis);
    if(await sessionToken()!==token)return unavailable;
    return {kind:'reviewed',basis,selection};
  }catch{return unavailable;}
}
export async function confirmClosedAdmissionForm(rawSchool:string,selection:unknown,confirmed:boolean){
  const noSend={kind:'not-sent' as const,message:'No reviewed draft request was sent. Return for a fresh current review.'};
  try{
    if(confirmed!==true||(await headers()).get('origin')!==appOrigin())return noSend;
    const school=reviewedFormSchool.parse(rawSchool),token=await sessionToken();if(!token)return noSend;
    const secret=key(),basis=await openReviewedForm(secret,token,school,selection);if(!basis)return noSend;
    const path='/api/v1/schools/'+school+'/admission-forms/reviewed-drafts';
    const outcome=await runReviewedForm(basis,{
      fresh:async()=>!!await openReviewedForm(secret,token,school,selection)&&await currentBasis(token,basis),
      claim:()=>claimReviewedForm(secret,token,basis),finish:finishReviewedForm,
      post:()=>response(path,token,basis.fields,'POST'),
      point:id=>response(path+'/'+reviewedFormSchool.parse(id),token),
    });
    if(outcome==='recorded'){
      // A refresh failure cannot turn a completed write into an invitation to resend.
      try{revalidatePath('/workspace/'+school+'/admissions/forms');}catch{/* Exact private readback is already confirmed. */}
      return {kind:'recorded' as const,message:'Exact closed form draft receipt and current private readback matched. Intake remains closed.'};
    }
    return outcome==='not-sent'?noSend:{kind:'uncertain' as const,message:'The reviewed creation could not be confirmed. Do not resend or search by form key.'};
  }catch{return noSend;}
}
