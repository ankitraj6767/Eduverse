import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {schoolIdSchema} from './contracts';
import {CONFERENCE_PAGE,staffConferenceCapability,staffConferenceScope,staffConferenceSlot,staffConferenceSlotLowerBound,
  type ConferencePlan,type StaffConferenceOperation,type StaffConferenceScope} from './staff-conference-contracts';

const base=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school);
function classPath(raw:StaffConferenceScope){
  const {school,year,cls}=staffConferenceScope.parse(raw);
  return base(school)+'/academic-years/'+year+'/classes/'+cls+'/conference-slots';
}
export async function staffConferenceCapabilities(token:string,school:string){
  return staffConferenceCapability.parse(await(await response(base(school)+'/conference-capabilities',token)).json());
}
export async function staffConferenceSlots(token:string,scope:StaffConferenceScope,after?:string){
  const query=new URLSearchParams({limit:String(CONFERENCE_PAGE+1),...(after?{after:schoolIdSchema.parse(after)}:{})});
  const rows=z.array(staffConferenceSlot).max(CONFERENCE_PAGE+1).parse(await(await response(classPath(scope)+'?'+query,token)).json());
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw new Error('Unexpected class conference slot order');
  return rows;
}
export class IncompleteConferenceSlotRead extends Error {}
export async function readExactStaffConferenceSlot(token:string,scope:StaffConferenceScope,slotId:string){
  const id=schoolIdSchema.parse(slotId).toLowerCase();
  const lower=staffConferenceSlotLowerBound(id);
  const query=new URLSearchParams({limit:'1',...(lower?{after:lower}:{})});
  const result=await response(classPath(scope)+'?'+query,token);
  if(result.status!==200)throw new IncompleteConferenceSlotRead();
  const body=await result.json().catch(()=>null);
  const rows=z.array(staffConferenceSlot).max(1).safeParse(body);
  if(!rows.success)throw new IncompleteConferenceSlotRead();
  const row=rows.data[0];
  if(!row)return null;
  if(row.id!==row.id.toLowerCase()||(lower!==null&&row.id<=lower))throw new IncompleteConferenceSlotRead();
  return row.id===id?row:null;
}
export async function planOwnConferenceSlot(token:string,scope:StaffConferenceScope,plan:ConferencePlan,zone:string){
  const {label,facilitatorLabel,startsAt,endsAt}=plan;
  const result=await response(classPath(scope),token,{label,facilitatorLabel,startsAt,endsAt},'POST');
  const row=staffConferenceSlot.parse(await result.json());
  if(result.status!==201||row.state!=='OPEN'||row.timezone!==zone||row.reserved||row.revision!==0||row.label!==label||row.facilitatorLabel!==facilitatorLabel||
    Date.parse(row.startsAt)!==Date.parse(startsAt)||Date.parse(row.endsAt)!==Date.parse(endsAt))throw new Error('Conference slot not confirmed');
  return row;
}
export async function changeExactConferenceSlot(token:string,scope:StaffConferenceScope,id:string,expectedRevision:number,operation:StaffConferenceOperation){
  const result=await response(classPath(scope)+'/'+schoolIdSchema.parse(id)+'/'+operation,token,{expectedRevision},'PUT');
  const row=staffConferenceSlot.parse(await result.json());
  if(result.status!==200||row.id!==id||row.state!==(operation==='cancel'?'CANCELLED':'OPEN')||row.reserved||row.revision!==expectedRevision+1)
    throw new Error('Exact conference slot change not confirmed');
  return row;
}
