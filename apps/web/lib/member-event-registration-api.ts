import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { eventSeatReceipt, memberEventCaps, memberEventStatus,type MemberEventReview } from './member-event-registration-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school);
const exact=(school:string,event:string)=>base(school)+'/my-calendar/events/'+z.uuid().parse(event)+'/registration';
export async function getMemberEventCaps(token:string,school:string) {
  return memberEventCaps.parse(await (await response(base(school)+'/calendar-event-registration/capabilities',token)).json());
}
export class IncompleteOwnEventSeat extends Error {
  constructor(){super('Incomplete own event seat');}
}
export class IncompleteLinkedEventSeat extends Error {
  constructor(){super('Incomplete linked event seat');}
}
export async function readMemberEventRegistration(token:string,school:string,event:string,child?:string) {
  const path=exact(school,event)+(child?'/children/'+z.uuid().parse(child):'');
  const result=await response(path,token);
  if(!child){
    const type=result.headers.get('Content-Type');
    if(result.status!==200||result.headers.has('Content-Range')||!type||type.includes(',')||
        type.split(';',1)[0]?.trim().toLowerCase()!=='application/json'||
        result.headers.get('Cache-Control')?.trim().toLowerCase()!=='no-store'){
      void result.body?.cancel().catch(()=>{});
      throw new IncompleteOwnEventSeat();
    }
    const raw:unknown=await result.json().catch((cause:unknown)=>{
      if(cause instanceof SyntaxError)throw new IncompleteOwnEventSeat();
      throw cause;
    });
    const parsed=memberEventStatus.safeParse(raw);
    if(!parsed.success)throw new IncompleteOwnEventSeat();
    return parsed.data;
  }
  const media=result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==200||result.headers.has('Content-Range')||media!=='application/json'){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteLinkedEventSeat();
  }
  const raw:unknown=await result.json().catch((cause:unknown)=>{
    if(cause instanceof SyntaxError)throw new IncompleteLinkedEventSeat();
    throw cause;
  });
  const parsed=memberEventStatus.safeParse(raw);
  if(!parsed.success)throw new IncompleteLinkedEventSeat();
  const status=parsed.data;
  if(status.canRegister||status.canCancel)throw new Error('Unexpected linked event write flags');
  return status;
}
async function readSeatAcknowledgement(result:Response,allowedStatuses:readonly number[]) {
  const media=result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
  if(!allowedStatuses.includes(result.status)||result.headers.has('Content-Range')||media!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new Error('Incomplete event seat acknowledgement');
  }
  return eventSeatReceipt.parse(await result.json());
}
export async function applyMemberEventReview(token:string,school:string,review:MemberEventReview) {
  const path=exact(school,review.event);
  if(review.kind==='submit-register'){
    const res=await response(path,token,{operationId:review.operation},'POST');
    const receipt=await readSeatAcknowledgement(res,[200,201]);
    if(receipt.state!=='REGISTERED'||receipt.revision!==0)throw new Error('Unexpected event seat receipt');
    return {replay:res.status===200};
  }
  const res=await response(path+'/'+review.registration+'/cancellation',token,{expectedRevision:review.revision},'PUT');
  const receipt=await readSeatAcknowledgement(res,[200]);
  if(receipt.id!==review.registration||receipt.state!=='CANCELLED'||receipt.revision!==1)
    throw new Error('Unexpected event cancellation receipt');
  return {replay:false};
}
