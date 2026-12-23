import {z} from 'zod';
import {rolloverReason,ROLLOVER_REASON_KEYS,type RolloverReason} from './academic-rollover-contracts.ts';
export const selectionId=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
 .refine(s=>s!=='00000000-0000-0000-0000-000000000000');
const choice={sourceYearId:selectionId,sourceClassId:selectionId,targetYearId:selectionId,targetClassId:selectionId};
export const selectedCohortScope=z.strictObject({school:selectionId,...choice});
export type SelectedCohortScope=z.output<typeof selectedCohortScope>;
export const selectedCohortPageQuery=z.strictObject({...choice,roster:z.literal('1').optional()});
export const selectedLearners=z.array(selectionId).min(1).max(50).refine(ids=>new Set(ids).size===ids.length);
export function parseSelectedLearners(manual:unknown,roster:unknown){
 if(typeof manual!=='string'||manual.length>1900||!Array.isArray(roster)||roster.length>50)return null;
 const known=manual===''?[]:manual.split(/\r?\n/);
 const found=selectedLearners.safeParse([...known,...roster]);return found.success?found.data:null;
}
const count=z.number().int().min(0).max(50);
const counts=z.strictObject({total:z.number().int().min(1).max(50),readyNewPlacement:count,readyExistingTargetPlacement:count,
 alreadyPromoted:count,otherPromotion:count,targetClassConflict:count,targetNotNextYear:count});
const keys:Record<RolloverReason,typeof ROLLOVER_REASON_KEYS[number]>={
 READY_NEW_PLACEMENT:'readyNewPlacement',READY_EXISTING_TARGET_PLACEMENT:'readyExistingTargetPlacement',
 ALREADY_PROMOTED:'alreadyPromoted',OTHER_PROMOTION:'otherPromotion',TARGET_CLASS_CONFLICT:'targetClassConflict',TARGET_NOT_NEXT_YEAR:'targetNotNextYear'
};
export const REASON_TEXT:Record<RolloverReason,string>={
 READY_NEW_PLACEMENT:'No target-year placement recorded',READY_EXISTING_TARGET_PLACEMENT:'Matching target placement recorded',
 ALREADY_PROMOTED:'Matching promotion already recorded',OTHER_PROMOTION:'Different promotion already recorded',
 TARGET_CLASS_CONFLICT:'Different target-class placement recorded',TARGET_NOT_NEXT_YEAR:'Target is not the next configured year'
};
export const selectedCohortResult=z.strictObject({schoolId:selectionId,...choice,schoolDay:z.iso.date().refine(d=>d.length===10&&d>='1900-01-01'&&d<='9999-12-31'),
 policy:z.literal('manual-next-year-v1'),targetIsNextYear:z.boolean(),
 rows:z.array(z.strictObject({studentId:selectionId,reason:rolloverReason})).min(1).max(50),counts})
 .refine(r=>{
   const observed=Object.fromEntries(ROLLOVER_REASON_KEYS.map(k=>[k,0])) as Record<typeof ROLLOVER_REASON_KEYS[number],number>;
   for(let i=0;i<r.rows.length;i++){
     const item=r.rows[i];if(i&&r.rows[i-1].studentId>=item.studentId)return false;
     if(r.targetIsNextYear?item.reason==='TARGET_NOT_NEXT_YEAR':
         ['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT','TARGET_CLASS_CONFLICT'].includes(item.reason))return false;
     observed[keys[item.reason]]++;
   }
   return r.counts.total===r.rows.length&&ROLLOVER_REASON_KEYS.every(k=>observed[k]===r.counts[k]);
 });
export type SelectedCohortResult=z.output<typeof selectedCohortResult>;
export const selectedRosterPage=z.array(z.strictObject({id:selectionId,studentNumber:z.string().min(1).max(40),displayName:z.string().min(1).max(160)})).max(25)
 .refine(rows=>new Set(rows.map(r=>r.id)).size===rows.length&&new Set(rows.map(r=>r.studentNumber)).size===rows.length);
export type SelectedRosterRow=z.output<typeof selectedRosterPage>[number];
export function exactSelectedResult(scope:SelectedCohortScope,ids:string[],r:SelectedCohortResult){
 const sorted=[...ids].sort();
 return scope.school===r.schoolId&&scope.sourceYearId===r.sourceYearId&&scope.sourceClassId===r.sourceClassId
 &&scope.targetYearId===r.targetYearId&&scope.targetClassId===r.targetClassId&&r.rows.length===sorted.length
 &&r.rows.every((row,i)=>row.studentId===sorted[i]);
}
export function selectedCohortApiPath(raw:SelectedCohortScope){
 const s=selectedCohortScope.parse(raw);
 return '/api/v1/schools/'+s.school+'/academic-years/'+s.sourceYearId+'/classes/'+s.sourceClassId+'/rollover-preview/selected';
}
export function selectedCohortPagePath(raw:SelectedCohortScope,roster=false){
 const {school,...choice}=selectedCohortScope.parse(raw);
 return '/workspace/'+school+'/academic-rollover-preview/selected-cohort?'+new URLSearchParams({...choice,...(roster?{roster:'1'}:{})});
}
