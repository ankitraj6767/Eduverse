import {z} from 'zod';

export const RESERVATIONS_STAFF_READ='library_reservations.staff.read',RESERVATIONS_STAFF_MANAGE='library_reservations.staff.manage';
export const RESERVATIONS_STAFF_GRANTS=[RESERVATIONS_STAFF_READ,RESERVATIONS_STAFF_MANAGE] as const;
export const RESERVATIONS_STAFF_PAGE=20;
export const reservationId=z.uuid().transform(value=>value.toLowerCase());
const count=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const reservationRevisionInput=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(count);
export const staffReservationCapability=z.strictObject({canRead:z.boolean(),canManage:z.boolean()}).refine(result=>result.canRead||result.canManage);
export const staffQueueReservation=z.strictObject({id:reservationId,studentId:reservationId,cursor:count.min(1),position:count.min(1),
  state:z.enum(['WAITING','READY']),expiresOn:z.iso.date(),revision:z.literal(0)}).refine(value=>value.position<=value.cursor);
export const staffReservationReceipt=z.strictObject({id:reservationId,revision:z.literal(1)});
export const reservationBookQuery=z.strictObject({book:reservationId.optional()});
export const reservationQueueQuery=z.strictObject({after:reservationRevisionInput.optional()});
export const staffReservationScope=z.strictObject({school:reservationId,book:reservationId});
export type StaffReservationCapability=z.output<typeof staffReservationCapability>;
export type StaffQueueReservation=z.output<typeof staffQueueReservation>;
export type StaffReservationReceipt=z.output<typeof staffReservationReceipt>;
export type StaffReservationScope=z.output<typeof staffReservationScope>;
export const reservationStaffGrants=(permissions:readonly string[],caps:StaffReservationCapability)=>({
  canRead:permissions.includes(RESERVATIONS_STAFF_READ)&&caps.canRead,canManage:permissions.includes(RESERVATIONS_STAFF_MANAGE)&&caps.canManage,
});
export function staffReservationPath(school:string,book?:string,after?:number,copyAfter?:string){
  const root='/workspace/'+reservationId.parse(school)+'/library-reservations';
  if(!book&&(after!==undefined||copyAfter!==undefined))throw new Error('Reservation cursor requires exact book');
  const query=new URLSearchParams();
  if(after!==undefined)query.set('after',String(count.parse(after)));
  if(copyAfter!==undefined)query.set('copyAfter',reservationId.parse(copyAfter));
  return root+(book?'/'+reservationId.parse(book):'')+(query.size?'?'+query:'');
}
export function sameReviewedReservation(a:StaffQueueReservation,b:StaffQueueReservation){
  return a.id===b.id&&a.studentId===b.studentId&&a.cursor===b.cursor&&a.position===b.position&&
    a.state===b.state&&a.expiresOn===b.expiresOn&&a.revision===b.revision;
}
