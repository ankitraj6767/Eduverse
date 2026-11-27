import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { eventSeatReceipt, memberEventCaps, memberEventStatus,type MemberEventReview } from './member-event-registration-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school);
const exact=(school:string,event:string)=>base(school)+'/my-calendar/events/'+z.uuid().parse(event)+'/registration';
export async function getMemberEventCaps(token:string,school:string) {
  return memberEventCaps.parse(await (await response(base(school)+'/calendar-event-registration/capabilities',token)).json());
}
export async function readMemberEventRegistration(token:string,school:string,event:string,child?:string) {
  const path=exact(school,event)+(child?'/children/'+z.uuid().parse(child):'');
  const status=memberEventStatus.parse(await (await response(path,token)).json());
  if(child&&(status.canRegister||status.canCancel))throw new Error('Unexpected linked event write flags');
  return status;
}
export async function applyMemberEventReview(token:string,school:string,review:MemberEventReview) {
  const path=exact(school,review.event);
  if(review.kind==='submit-register'){
    const res=await response(path,token,{operationId:review.operation},'POST');
    const receipt=eventSeatReceipt.parse(await res.json());
    if(![200,201].includes(res.status)||receipt.state!=='REGISTERED'||receipt.revision!==0)throw new Error('Unexpected event seat receipt');
    return {replay:res.status===200};
  }
  const res=await response(path+'/'+review.registration+'/cancellation',token,{expectedRevision:review.revision},'PUT');
  const receipt=eventSeatReceipt.parse(await res.json());
  if(res.status!==200||receipt.id!==review.registration||receipt.state!=='CANCELLED'||receipt.revision!==1)
    throw new Error('Unexpected event cancellation receipt');
  return {replay:false};
}
