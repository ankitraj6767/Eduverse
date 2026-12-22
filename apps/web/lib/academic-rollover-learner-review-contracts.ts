import {z} from 'zod';
import {rolloverId,rolloverSnapshot} from './academic-rollover-contracts.ts';
import {calendarDay} from './calendar-event-contracts.ts';

const id=rolloverId.refine(value=>value!=='00000000-0000-0000-0000-000000000000');
const choiceFields={sourceYearId:id,sourceClassId:id,targetYearId:id,targetClassId:id};
export const learnerReviewChoice=z.strictObject(choiceFields)
  .refine(value=>value.sourceYearId!==value.targetYearId);
export const learnerReviewScope=z.strictObject({school:id,...choiceFields})
  .refine(value=>value.sourceYearId!==value.targetYearId);
export const learnerReviewId=id;
export type LearnerReviewScope=z.output<typeof learnerReviewScope>;
export const reviewedLearnerProof=z.strictObject({
  fingerprint:rolloverSnapshot,
  schoolDay:calendarDay,
  schoolTimezone:z.string().min(1).max(64).regex(/^[A-Za-z0-9_+.\/:\-]+$/),
  reason:z.enum(['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT']),
  applyAvailable:z.literal(false),
});
export type ReviewedLearnerProof=z.output<typeof reviewedLearnerProof>;

export function individualRolloverPath(raw:LearnerReviewScope){
  const {school,...choice}=learnerReviewScope.parse(raw);
  return '/workspace/'+school+'/academic-rollover-preview/reviewed-learner?'+new URLSearchParams(choice);
}
