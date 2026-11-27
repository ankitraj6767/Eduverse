import {z} from 'zod';
import {staffHelpdeskId,staffHelpdeskPath,type HelpdeskReceipt} from './staff-helpdesk-contracts.ts';

export const STAFF_MESSAGE_PAGE=20,STAFF_MESSAGE_MAX=1000;
const sequence=z.number().int().min(1).max(STAFF_MESSAGE_MAX);
export const staffNoteAfter=z.string().regex(/^(0|[1-9]\d{0,3})$/).transform(Number).pipe(z.number().int().min(0).max(STAFF_MESSAGE_MAX));
export const staffNoteQuery=z.strictObject({after:staffNoteAfter.optional()});
export const staffNoteBody=z.string().max(2400).transform(value=>value.replace(/\r\n/g,'\n'))
  .refine(value=>!/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/u.test(value))
  .transform(value=>value.trim()).pipe(z.string().min(1));
const immutableNoteText=z.string().min(1).max(2400)
  .refine(value=>!/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/u.test(value));
export const staffNote=z.strictObject({id:staffHelpdeskId,sequence,authorKind:z.enum(['MEMBER','SUPPORT']),body:immutableNoteText,
  createdAt:z.iso.datetime({offset:true})});
export const staffNoteSelection=z.strictObject({operationId:staffHelpdeskId,body:staffNoteBody});
export const staffNoteScope=z.strictObject({school:staffHelpdeskId,ticket:staffHelpdeskId});
export type StaffNoteScope=z.output<typeof staffNoteScope>;
export type StaffNoteSelection=z.output<typeof staffNoteSelection>;
export type StaffHelpdeskNote=z.output<typeof staffNote>;
export function mayPostStaffNote(ticket:Pick<HelpdeskReceipt,'state'|'assignedToMe'>,canManage:boolean){
  return canManage&&ticket.state==='IN_PROGRESS'&&ticket.assignedToMe;
}
export function staffNotePath(raw:StaffNoteScope,after?:number){
  const {school,ticket}=staffNoteScope.parse(raw);
  return staffHelpdeskPath(school,'queue',ticket)+'/messages'+(after===undefined?'':'?'+new URLSearchParams({after:String(staffNoteAfter.parse(String(after)))}));
}
export function orderedStaffNotes(rows:StaffHelpdeskNote[],after=0){
  return new Set(rows.map(({id})=>id)).size===rows.length&&rows.every((row,index)=>row.sequence===after+index+1);
}
