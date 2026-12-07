import 'server-only';
import {ApiError,response} from './api';
import {objectiveCapability,objectiveContext,objectiveDraft,objectiveDraftUpdate,objectiveId,objectivePointerUpdate,
  objectivePublished,objectiveReceipt,objectiveScope,type ObjectiveAction,type ObjectiveDraftUpdate,type ObjectivePointerUpdate,type ObjectiveScope}
  from './curriculum-objective-contracts';

const base=(school:string)=>'/api/v1/schools/'+objectiveId.parse(school);
export function exactObjectiveApiPath(raw:ObjectiveScope){
  const {schoolId,yearId,termId,classId,subjectId}=objectiveScope.parse(raw);
  return base(schoolId)+'/academic-years/'+yearId+'/terms/'+termId+'/classes/'+classId+'/subjects/'+subjectId+'/curriculum-objectives';
}
export async function getObjectiveCapability(token:string,school:string){
  return objectiveCapability.parse(await(await response(base(school)+'/curriculum-objectives/capabilities',token)).json());
}
export async function getObjectiveContext(token:string,scope:ObjectiveScope){
  return objectiveContext.parse(await(await response(exactObjectiveApiPath(scope)+'/context',token)).json());
}
async function optional<T>(lookup:()=>Promise<T>){
  try{return await lookup();}
  catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export class UnverifiedObjectiveDraft extends Error {
  constructor(){super('Unverified exact objectives draft');}
}
export async function getObjectiveDraft(token:string,scope:ObjectiveScope){
  return optional(async()=>{
    const result=await response(exactObjectiveApiPath(scope)+'/draft',token);
    if(result.status!==200||result.headers.has('content-range')){
      void result.body?.cancel().catch(()=>{});
      throw new UnverifiedObjectiveDraft();
    }
    const payload:unknown=await result.json().catch(()=>{throw new UnverifiedObjectiveDraft();});
    const draft=objectiveDraft.safeParse(payload);
    if(!draft.success)throw new UnverifiedObjectiveDraft();
    return draft.data;
  });
}
export async function getPublishedObjectives(token:string,scope:ObjectiveScope){
  return optional(async()=>objectivePublished.parse(await(await response(exactObjectiveApiPath(scope)+'/published',token)).json()));
}
export async function writeObjectiveDraft(token:string,scope:ObjectiveScope,raw:ObjectiveDraftUpdate){
  const input=objectiveDraftUpdate.parse(raw);
  const res=await response(exactObjectiveApiPath(scope)+'/draft',token,input,'PUT');
  const receipt=objectiveReceipt.parse(await res.json());
  if(res.status!==200||receipt.revision!==input.expectedRevision+1||!receipt.snapshotId)throw Error('Exact draft save was not confirmed');
  return receipt;
}
export async function writeObjectivePointer(token:string,scope:ObjectiveScope,action:ObjectiveAction,raw:ObjectivePointerUpdate){
  const input=objectivePointerUpdate.parse(raw);
  const res=await response(exactObjectiveApiPath(scope)+'/'+action,token,input,'POST');
  const media=res.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase();
  if(res.status!==200||res.headers.has('content-range')||media!=='application/json'){
    void res.body?.cancel().catch(()=>{});
    throw Error('Exact objectives change was not confirmed');
  }
  const receipt=objectiveReceipt.parse(await res.json());
  if(receipt.revision!==input.expectedRevision+1||receipt.snapshotId!==input.snapshotId)
    throw Error('Exact objectives change was not confirmed');
  return receipt;
}
