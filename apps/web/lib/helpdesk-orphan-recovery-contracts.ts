import {z} from 'zod';

export const HELPDESK_RECOVER='helpdesk.queue.recover';
const id=z.uuid();
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
export const recoveryRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
export const helpdeskRecoveryScope=z.strictObject({school:id,ticket:id});
export const helpdeskRecoveryContext=z.strictObject({revision,canReturnToQueue:z.boolean()});
export const helpdeskRecoveryInput=z.strictObject({expectedRevision:recoveryRevision});
export const helpdeskRecoveryReceipt=z.strictObject({id,state:z.literal('OPEN'),revision:revision.min(1)});
export const helpdeskRecoveryReview=helpdeskRecoveryScope.extend({revision:recoveryRevision});
export const helpdeskRecoveryQuery=z.strictObject({review:z.string().min(30).max(1600)});
export type HelpdeskRecoveryScope=z.output<typeof helpdeskRecoveryScope>;
export type HelpdeskRecoveryContext=z.output<typeof helpdeskRecoveryContext>;
export type HelpdeskRecoveryReview=z.output<typeof helpdeskRecoveryReview>;
export type HelpdeskRecoveryReceipt=z.output<typeof helpdeskRecoveryReceipt>;

export function canReadHelpdeskRecovery(permissions:readonly string[]){
  return permissions.includes('helpdesk.queue.read')&&permissions.includes(HELPDESK_RECOVER);
}
export function exactHelpdeskRecoveryPath(scope:HelpdeskRecoveryScope,review:string) {
  const exact=helpdeskRecoveryScope.parse(scope);
  return '/workspace/'+exact.school+'/helpdesk/queue/'+exact.ticket+'/return-to-queue?'+new URLSearchParams({review});
}
export function matchesHelpdeskRecoveryContext(current:HelpdeskRecoveryContext,revision:number){
  return recoveryRevision.safeParse(revision).success&&current.canReturnToQueue&&current.revision===revision;
}
export function matchesHelpdeskRecoveryReceipt(review:HelpdeskRecoveryReview,receipt:HelpdeskRecoveryReceipt){
  return receipt.id===review.ticket&&receipt.state==='OPEN'&&receipt.revision===review.revision+1;
}
