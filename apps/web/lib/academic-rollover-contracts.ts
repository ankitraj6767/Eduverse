import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const ACADEMIC_ROLLOVER_GRANTS=['academic_rollover.preview','academics.manage','students.read'];
export function hasAcademicRolloverGrants(permissions:string[]){
  return ACADEMIC_ROLLOVER_GRANTS.every(grant=>permissions.includes(grant));
}
export const rolloverId=z.uuid().transform(id=>id.toLowerCase());
export const rolloverChoice=z.object({sourceYearId:rolloverId,sourceClassId:rolloverId,targetYearId:rolloverId,targetClassId:rolloverId});
export const rolloverScope=rolloverChoice.extend({school:rolloverId});
export const rolloverYears=z.object({sourceYearId:rolloverId,targetYearId:rolloverId});
export const rolloverCapability=z.object({enabled:z.literal(true)});
export const rolloverSnapshot=z.string().regex(/^[a-f0-9]{64}$/);
const label=z.string().trim().min(1).max(100);
export const rolloverOffering=z.object({
  yearId:rolloverId,yearLabel:label,startsOn:calendarDay,endsOn:calendarDay,
  classId:rolloverId,classLabel:label,section:z.string().max(80),
}).refine(value=>value.startsOn<=value.endsOn);
const count=z.number().int().min(0).max(1000);
export const ROLLOVER_REASON_KEYS=['readyNewPlacement','readyExistingTargetPlacement','alreadyPromoted','otherPromotion',
  'targetClassConflict','targetNotNextYear'] as const;
export const rolloverCounts=z.object({total:count,readyNewPlacement:count,readyExistingTargetPlacement:count,alreadyPromoted:count,
  otherPromotion:count,targetClassConflict:count,targetNotNextYear:count})
  .refine(row=>ROLLOVER_REASON_KEYS.reduce((sum,key)=>sum+row[key],0)===row.total);
// The pair proves the strict date boundary, but only the server knows all configured year starts.
export const rolloverPreview=z.object({
  source:rolloverOffering,target:rolloverOffering,schoolToday:calendarDay,policy:z.literal('manual-next-year-v1'),
  targetIsNextYear:z.boolean(),snapshot:rolloverSnapshot,counts:rolloverCounts,
}).refine(row=>row.targetIsNextYear
  ? row.target.startsOn>row.source.endsOn&&row.counts.targetNotNextYear===0
  : row.counts.readyNewPlacement===0&&row.counts.readyExistingTargetPlacement===0&&row.counts.targetClassConflict===0);
export const rolloverReason=z.enum(['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT','ALREADY_PROMOTED','OTHER_PROMOTION',
  'TARGET_CLASS_CONFLICT','TARGET_NOT_NEXT_YEAR']);
export const rolloverExactReason=z.object({reason:rolloverReason,canUseManualPromotion:z.boolean(),snapshot:rolloverSnapshot})
  .refine(row=>row.canUseManualPromotion===['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT','ALREADY_PROMOTED'].includes(row.reason));
export type RolloverScope=z.output<typeof rolloverScope>;
export type RolloverChoice=z.output<typeof rolloverChoice>;
export type RolloverPreview=z.output<typeof rolloverPreview>;
export type RolloverReason=z.output<typeof rolloverReason>;
export type RolloverOffering=z.output<typeof rolloverOffering>;

export const ROLLOVER_REASON_LABELS={
  readyNewPlacement:'Eligible for a new target placement',
  readyExistingTargetPlacement:'Matching target placement already exists',
  alreadyPromoted:'Already promoted to this target',
  otherPromotion:'Existing promotion to a different target',
  targetClassConflict:'Existing placement in a different target class',
  targetNotNextYear:'Target year is not the next eligible year',
};
export const EXACT_ROLLOVER_REASONS:Record<RolloverReason,{title:string;explanation:string}>={
  READY_NEW_PLACEMENT:{title:ROLLOVER_REASON_LABELS.readyNewPlacement,explanation:'No placement was found for this learner in the selected target year.'},
  READY_EXISTING_TARGET_PLACEMENT:{title:ROLLOVER_REASON_LABELS.readyExistingTargetPlacement,explanation:'The saved target placement matches the selected class.'},
  ALREADY_PROMOTED:{title:ROLLOVER_REASON_LABELS.alreadyPromoted,explanation:'An existing promotion already matches these exact source and target selections.'},
  OTHER_PROMOTION:{title:ROLLOVER_REASON_LABELS.otherPromotion,explanation:'The saved promotion from this source year does not match the selected target.'},
  TARGET_CLASS_CONFLICT:{title:ROLLOVER_REASON_LABELS.targetClassConflict,explanation:'The saved target-year placement is not in the selected class.'},
  TARGET_NOT_NEXT_YEAR:{title:ROLLOVER_REASON_LABELS.targetNotNextYear,explanation:'The target does not start at the earliest configured date strictly after the source year ends.'},
};
export function academicRolloverPath(school:string,choice?:RolloverChoice){
  const path='/workspace/'+rolloverId.parse(school)+'/academic-rollover-preview';
  return choice?path+'?'+new URLSearchParams(rolloverChoice.parse(choice)):path;
}
export function matchesRolloverOfferings(scope:RolloverScope,preview:RolloverPreview){
  return scope.sourceYearId===preview.source.yearId&&scope.sourceClassId===preview.source.classId&&
    scope.targetYearId===preview.target.yearId&&scope.targetClassId===preview.target.classId;
}
