import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {hasBareNoStore} from './private-response-cache';
import {SUBSTITUTION_PAGE,substitutionActions,substitutionCandidate,substitutionContext,substitutionDraft,substitutionLocation,
  substitutionReceipt,substitutionRecord,substitutionTransition,type SubstitutionLocation,type SubstitutionTransition} from './staff-substitution-contracts';
import {substitutionId} from './teacher-substitution-capability-contracts';

function exact(raw:SubstitutionLocation){
  const {school,year,cls,term,period,date}=substitutionLocation.parse(raw);
  return '/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/terms/'+term+'/timetable/'+period+'/substitutions/'+date;
}
const page=(after?:string)=>'?'+new URLSearchParams({limit:String(SUBSTITUTION_PAGE+1),...(after?{after:substitutionId.parse(after)}:{})});
function checkOrder(rows:{id:string}[],after?:string){
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw Error('Unexpected substitution list order');
}
export async function getSubstitutionContext(token:string,scope:SubstitutionLocation){
  const context=substitutionContext.parse(await(await response(exact(scope)+'/context',token)).json());
  if(context.coverOn!==scope.date)throw Error('Unexpected dated substitution occurrence');
  return context;
}
export async function getSubstitutionCandidates(token:string,scope:SubstitutionLocation,after?:string){
  const rows=z.array(substitutionCandidate).max(SUBSTITUTION_PAGE+1)
    .parse(await(await response(exact(scope)+'/candidates'+page(after),token)).json());
  checkOrder(rows,after);return rows;
}
export async function getSubstitutionRecords(token:string,scope:SubstitutionLocation,after?:string){
  const rows=z.array(substitutionRecord).max(SUBSTITUTION_PAGE+1).parse(await(await response(exact(scope)+page(after),token)).json());
  checkOrder(rows,after);
  if(rows.some(row=>row.coverOn!==scope.date))throw Error('Unexpected dated substitution record');
  return rows;
}
export async function getSubstitutionRecord(token:string,scope:SubstitutionLocation,id:string){
  const row=substitutionRecord.parse(await(await response(exact(scope)+'/'+substitutionId.parse(id),token)).json());
  if(row.id!==id||row.coverOn!==scope.date)throw Error('Unexpected dated substitution record');
  return row;
}
export async function getSubstitutionActions(token:string,scope:SubstitutionLocation,id:string){
  return substitutionActions.parse(await(await response(exact(scope)+'/'+substitutionId.parse(id)+'/actions',token)).json());
}
export class UnverifiedSubstitutionDetail extends Error {
  constructor(){super('Current exact substitution could not be verified');}
}
async function verifiedDetailReply<S extends z.ZodType>(token:string,path:string,schema:S):Promise<z.output<S>>{
  const reply=await response(path,token);
  const media=reply.headers.get('content-type');
  if(reply.status!==200||reply.headers.has('content-range')||!media||media.includes(',')||
      media.split(';',1)[0]?.trim().toLowerCase()!=='application/json'||
      !hasBareNoStore(reply.headers.get('cache-control'))){
    void reply.body?.cancel().catch(()=>{});
    throw new UnverifiedSubstitutionDetail();
  }
  const payload:unknown=await reply.json().catch(()=>{throw new UnverifiedSubstitutionDetail();});
  const parsed=schema.safeParse(payload);
  if(!parsed.success)throw new UnverifiedSubstitutionDetail();
  return parsed.data;
}
export async function readCurrentSubstitutionDetail(token:string,scope:SubstitutionLocation,id:string,withActions:boolean){
  const occurrence=exact(scope), target=occurrence+'/'+substitutionId.parse(id);
  const record=await verifiedDetailReply(token,target,substitutionRecord);
  if(record.id!==id||record.coverOn!==scope.date)throw new UnverifiedSubstitutionDetail();
  const context=await verifiedDetailReply(token,occurrence+'/context',substitutionContext);
  if(context.coverOn!==scope.date)throw new UnverifiedSubstitutionDetail();
  const flags=withActions?await verifiedDetailReply(token,target+'/actions',substitutionActions):null;
  return {context,record,flags};
}
export async function createSubstitution(token:string,scope:SubstitutionLocation,candidateId:string){
  const input=substitutionDraft.parse({candidateId});
  const res=await response(exact(scope),token,input,'POST');
  const result=substitutionReceipt.parse(await res.json());
  if(res.status!==201||result.revision!==0||result.state!=='DRAFT')throw Error('Dated substitution draft was not confirmed');
  return result;
}
export async function moveSubstitution(token:string,scope:SubstitutionLocation,id:string,raw:SubstitutionTransition){
  const input=substitutionTransition.parse(raw);
  const res=await response(exact(scope)+'/'+substitutionId.parse(id)+'/state',token,input,'PUT');
  const result=substitutionReceipt.parse(await res.json());
  if(res.status!==200||result.id!==id||result.state!==input.state||result.revision!==input.expectedRevision+1)
    throw Error('Exact dated substitution change was not confirmed');
  return result;
}
