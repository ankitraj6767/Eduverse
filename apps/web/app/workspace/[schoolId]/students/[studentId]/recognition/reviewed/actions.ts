'use server';
import {headers} from 'next/headers';
import {z} from 'zod';
import {response} from '../../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../../lib/auth';
import {membershipSchema} from '../../../../../../../lib/contracts';
import {readPipelineCopyPrivateWire} from '../../../../../../../lib/reviewed-pipeline-copy-wire';
import {reviewedScope,reviewedInput,reviewedCaps,reviewedContext,reviewWire,samePlacement,matchesReview,sealRecognition,openRecognition,claimRecognition,finishRecognition,runRecognition,type ReviewedBasis,type ReviewedScope,type ReviewedPlacement} from '../../../../../../../lib/reviewed-recognition-draft';
const noSend={kind:'not-sent' as const,message:'The current exact review could not be verified. No creation was sent.'};
const path=(s:ReviewedScope)=>'/api/v1/schools/'+s.schoolId+'/students/'+s.studentId+'/recognition';
async function member(token:string,scope:ReviewedScope){
  if(await sessionToken()!==token)return null;
  const rows=z.array(membershipSchema.extend({permissions:z.array(z.string().max(80))}).strict()).max(500)
    .parse(await readPipelineCopyPrivateWire(await response('/api/v1/me/schools',token),[200],true));
  if(await sessionToken()!==token||new Set(rows.map(r=>r.id)).size!==rows.length)return null;
  const row=rows.find(r=>r.id===scope.schoolId);
  return row?.permissions.includes('recognition.draft')&&new Set(row.permissions).size===row.permissions.length?row:null;
}
async function current(token:string,s:ReviewedScope,year:string){
  const before=await member(token,s);if(!before)return null;
  const caps=reviewedCaps.parse(await readPipelineCopyPrivateWire(await response('/api/v1/schools/'+s.schoolId+'/recognition/capabilities',token),[200],true));
  if(!caps.canDraft)return null;
  const ctx=reviewedContext.parse(await readPipelineCopyPrivateWire(await response(path(s)+'/draft-context',token),[200],true));
  const afterCaps=reviewedCaps.parse(await readPipelineCopyPrivateWire(await response('/api/v1/schools/'+s.schoolId+'/recognition/capabilities',token),[200],true));
  const after=await member(token,s);
  if(!after||!afterCaps.canDraft||afterCaps.schoolToday!==caps.schoolToday||caps.canRead!==afterCaps.canRead||
    before.permissions.includes('recognition.records.read')!==after.permissions.includes('recognition.records.read'))return null;
  const placement=ctx.placements.find(r=>r.academicYearId===year);
  return placement?{placement,day:caps.schoolToday,canRead:caps.canRead&&after.permissions.includes('recognition.records.read')}:null;
}
function same(a:{placement:ReviewedPlacement;day:string;canRead:boolean},b:{placement:ReviewedPlacement;day:string;canRead:boolean}){
  return a.day===b.day&&a.canRead===b.canRead&&samePlacement(a.placement,b.placement);
}
export async function prepareRecognition(rawScope:unknown,rawInput:unknown):Promise<typeof noSend|{kind:'reviewed';basis:ReviewedBasis;selection:string}>{
  try{
    if((await headers()).get('origin')!==appOrigin())return noSend;
    const scope=reviewedScope.parse(rawScope),input=reviewedInput.parse(rawInput),token=await sessionToken();if(!token)return noSend;
    const c=await current(token,scope,input.academicYearId);if(!c)return noSend;
    const r=reviewWire.parse(await readPipelineCopyPrivateWire(await response(path(scope)+'/reviewed-draft/review',token,input,'POST'),[200],true));
    const again=await current(token,scope,input.academicYearId);
    if(!again||!same(c,again)||!matchesReview(input,c.placement,c.day,r))return noSend;
    const basis={scope,input,...c,operationId:r.operationId,expectedFingerprint:r.expectedFingerprint};
    const selection=await sealRecognition(key(),token,basis);
    if(await sessionToken()!==token)return noSend;
    return {kind:'reviewed',basis,selection};
  }catch{return noSend;}
}
export async function confirmRecognition(rawScope:unknown,selection:unknown,confirmed:boolean){
  try{
    if(confirmed!==true||(await headers()).get('origin')!==appOrigin())return noSend;
    const scope=reviewedScope.parse(rawScope),token=await sessionToken();if(!token)return noSend;
    const secret=key(),b=await openRecognition(secret,token,scope,selection);if(!b)return noSend;
    const outcome=await runRecognition(b,{fresh:async()=>{
      const c=await current(token,scope,b.input.academicYearId);
      return !!c&&same(c,b)&&!!await openRecognition(secret,token,scope,selection)&&await sessionToken()===token;
    },claim:()=>claimRecognition(secret,token,b),finish:finishRecognition,
    post:()=>response(path(scope)+'/reviewed-draft/confirm',token,{...b.input,operationId:b.operationId,expectedFingerprint:b.expectedFingerprint},'POST'),
    point:id=>response(path(scope)+'/'+id,token)});
    if(outcome==='recorded'||outcome==='observed')return {kind:outcome,message:outcome==='observed'?'Exact private draft receipt and current readback matched. Not released.':'Exact private draft receipt matched. No record read was requested. Not released.'};
    if(outcome==='uncertain')return {kind:outcome,message:'Creation could not be confirmed. Do not resend or search for a matching title.'};
    return noSend;
  }catch{return noSend;}
}
