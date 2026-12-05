import {z} from 'zod';

export const LEAVE_REQUEST='leave.request',LEAVE_REVIEW='leave.review',LEAVE_CONFIGURE='leave.categories.manage',LEAVE_ADMIN_PAGE=20;
export const LEAVE_ADMIN_GRANTS=[LEAVE_REVIEW,LEAVE_CONFIGURE] as const;
export const leaveAdminId=z.uuid().transform(value=>value.toLowerCase());
const label=(n:number)=>z.string().min(1).max(n).regex(/^[^\p{Cc}]+$/u);
const labelInput=z.string().max(120).regex(/^[^\p{Cc}]+$/u).transform(value=>value.trim()).pipe(z.string().min(1));
const code=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
const codeInput=z.string().max(32).trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/).transform(value=>value.toUpperCase());
const revision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const leaveAdminRevision=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const date=z.iso.date().refine(value=>value>='0001-01-01');
export const leaveAdminCapability=z.strictObject({canRequest:z.boolean(),canReview:z.boolean(),canConfigure:z.boolean(),schoolToday:date});
export const staffLeaveAdminCategory=z.strictObject({id:leaveAdminId,code,label:label(120),enabled:z.boolean(),revision});
export const createStaffLeaveCategory=z.strictObject({code:codeInput,label:labelInput});
export const editStaffLeaveCategory=z.strictObject({label:labelInput,enabled:z.enum(['enabled','disabled']).transform(value=>value==='enabled'),
  expectedRevision:leaveAdminRevision});
export const leaveAdminStates=z.enum(['PENDING','APPROVED','REJECTED','WITHDRAWN']);
export const LEAVE_ADMIN_STATES={PENDING:'Pending review',APPROVED:'Approved',REJECTED:'Rejected',WITHDRAWN:'Withdrawn'} as const;
export const staffLeaveReviewItem=z.strictObject({
  id:leaveAdminId,categoryId:leaveAdminId,categoryLabel:label(120),startsOn:date,endsOn:date,
  state:leaveAdminStates,revision,staffLabel:label(120),
}).refine(value=>value.startsOn<=value.endsOn);
export const leaveAdminDecision=z.enum(['APPROVE','REJECT']);
export const leaveAdminPageQuery=z.strictObject({after:leaveAdminId.optional()});
export type LeaveAdminCapability=z.output<typeof leaveAdminCapability>;
export type StaffLeaveAdminCategory=z.output<typeof staffLeaveAdminCategory>;
export type StaffLeaveReviewItem=z.output<typeof staffLeaveReviewItem>;
export type LeaveAdminDecision=z.output<typeof leaveAdminDecision>;
export function leaveAdminGrants(caps:LeaveAdminCapability,permissions:readonly string[]){
  return {canReview:caps.canReview&&permissions.includes(LEAVE_REVIEW),canConfigure:caps.canConfigure&&permissions.includes(LEAVE_CONFIGURE)};
}
export function canDecideStaffLeave(row:StaffLeaveReviewItem){
  return row.state==='PENDING'&&row.revision<Number.MAX_SAFE_INTEGER;
}
export function sameStaffLeaveSnapshot(a:StaffLeaveReviewItem,b:StaffLeaveReviewItem){
  return a.id===b.id&&a.categoryId===b.categoryId&&a.categoryLabel===b.categoryLabel&&
    a.startsOn===b.startsOn&&a.endsOn===b.endsOn&&a.staffLabel===b.staffLabel;
}
export function staffLeaveExactPath(school:string,id:string,queueAfter?:string,recheck=false){
  const base=staffLeaveAdminPath(school,'review',id);
  const after=leaveAdminId.safeParse(queueAfter);
  const query=new URLSearchParams();
  if(after.success&&after.data<leaveAdminId.parse(id))query.set('queueAfter',after.data);
  if(recheck)query.set('view','recorded');
  return query.size?base+'?'+query:base;
}
export function staffLeaveAdminPath(school:string,section?:'categories'|'review',id?:string,after?:string){
  if(id&&(section!=='review'||after))throw new Error('Exact staff leave route cannot be paged');
  const root='/workspace/'+leaveAdminId.parse(school)+'/staff-leave';
  return root+(section?'/'+section:'')+(id?'/'+leaveAdminId.parse(id):'')+
    (after?'?'+new URLSearchParams({after:leaveAdminId.parse(after)}):'');
}
