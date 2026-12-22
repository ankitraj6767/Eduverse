import {z} from 'zod';
import {ACADEMIC_ROLLOVER_GRANTS,rolloverSnapshot} from './academic-rollover-contracts.ts';
import {reviewedLearnerProof} from './academic-rollover-learner-review-contracts.ts';

export const learnerApplyId=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
export const learnerApplyScope=z.strictObject({school:learnerApplyId,sourceYearId:learnerApplyId,sourceClassId:learnerApplyId,
  targetYearId:learnerApplyId,targetClassId:learnerApplyId}).refine(value=>value.sourceYearId!==value.targetYearId);
export const learnerApplyProof=reviewedLearnerProof.extend({applyAvailable:z.literal(true)});
export const learnerApplyReview=z.strictObject({scope:learnerApplyScope,learner:learnerApplyId,proof:learnerApplyProof});
export type LearnerApplyReview=z.output<typeof learnerApplyReview>;
export const learnerApplyReceipt=z.strictObject({schoolId:learnerApplyId,studentId:learnerApplyId,
  sourceYearId:learnerApplyId,sourceClassId:learnerApplyId,targetYearId:learnerApplyId,targetClassId:learnerApplyId,
  promotedAt:z.iso.datetime({offset:true})});
export type LearnerApplyReceipt=z.output<typeof learnerApplyReceipt>;
export const recordedRolloverTarget=z.strictObject({reason:z.enum(['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT','ALREADY_PROMOTED',
  'OTHER_PROMOTION','TARGET_CLASS_CONFLICT','TARGET_NOT_NEXT_YEAR']),canUseManualPromotion:z.boolean(),snapshot:rolloverSnapshot})
  .refine(row=>row.canUseManualPromotion===['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT','ALREADY_PROMOTED'].includes(row.reason));

export function canConfirmLearnerRollover(permissions:readonly string[]){
  return permissions.includes('academic_rollover.apply')&&ACADEMIC_ROLLOVER_GRANTS.every(grant=>permissions.includes(grant));
}
export function matchesLearnerApplyReceipt(row:LearnerApplyReceipt,review:LearnerApplyReview){
  const s=review.scope;
  return row.schoolId===s.school&&row.studentId===review.learner&&row.sourceYearId===s.sourceYearId&&
    row.sourceClassId===s.sourceClassId&&row.targetYearId===s.targetYearId&&row.targetClassId===s.targetClassId;
}
export function sameLearnerApplyProof(a:z.output<typeof learnerApplyProof>,b:z.output<typeof learnerApplyProof>){
  return a.fingerprint===b.fingerprint&&a.schoolDay===b.schoolDay&&a.schoolTimezone===b.schoolTimezone&&a.reason===b.reason;
}
