import {z} from 'zod';
import {canInspectClassStaff,classStaffAccount} from './class-staff-inspection-contracts.ts';

export const storedClassStaffState=z.enum(['ABSENT','VIEW','MARK']);
export type StoredClassStaffState=z.output<typeof storedClassStaffState>;
const canonicalClassStaffId=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const classStaffOperation=canonicalClassStaffId;
export const reviewedClassStaffScope=z.strictObject({school:canonicalClassStaffId,year:canonicalClassStaffId,cls:canonicalClassStaffId});
// Historical native receipt is a literal recorded subject, not a manual query.
// FormData may replace unmatched surrogates with U+FFFD; only manual input
// and review tickets must reject that ambiguity. Never normalize a receipt.
const recordedClassStaffSubject=z.string().min(1).max(255).regex(/^[^\p{Cc}\p{Cf}\p{Cs}]+$/u)
  .refine(value=>value.trim()===value&&value.length>0);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
export const reviewedClassStaffSnapshot=z.strictObject({revision,state:storedClassStaffState});
export type ReviewedClassStaffSnapshot=z.output<typeof reviewedClassStaffSnapshot>;
export const classStaffInspectionProof=z.strictObject({scope:reviewedClassStaffScope,subject:classStaffAccount,snapshot:reviewedClassStaffSnapshot});
export type ClassStaffInspectionProof=z.output<typeof classStaffInspectionProof>;
export const classStaffChangeReview=classStaffInspectionProof.extend({operationId:classStaffOperation,desiredState:storedClassStaffState})
  .refine(row=>row.snapshot.revision<Number.MAX_SAFE_INTEGER&&row.desiredState!==row.snapshot.state);
export type ClassStaffChangeReview=z.output<typeof classStaffChangeReview>;
export const classStaffChangeReceipt=z.strictObject({
  operationId:classStaffOperation,subject:recordedClassStaffSubject,expectedRevision,expectedState:storedClassStaffState,
  desiredState:storedClassStaffState,resultRevision:revision,
}).refine(row=>row.expectedState!==row.desiredState&&row.resultRevision===row.expectedRevision+1);
export type ClassStaffChangeReceipt=z.output<typeof classStaffChangeReceipt>;

export function allowedClassStaffChanges(permissions:readonly string[],snapshot:ReviewedClassStaffSnapshot):StoredClassStaffState[]{
  if(!canInspectClassStaff(permissions)||snapshot.revision===Number.MAX_SAFE_INTEGER)return [];
  const view=permissions.includes('students.read')&&permissions.includes('attendance.read');
  const choices:StoredClassStaffState[]=['ABSENT'];
  if(view)choices.push('VIEW');
  if(view&&permissions.includes('attendance.manage'))choices.push('MARK');
  return choices.filter(state=>state!==snapshot.state);
}
export function sameClassStaffSnapshot(a:ReviewedClassStaffSnapshot,b:ReviewedClassStaffSnapshot){
  return a.revision===b.revision&&a.state===b.state;
}
export function matchesClassStaffReceipt(row:ClassStaffChangeReceipt,review:ClassStaffChangeReview){
  return row.operationId===review.operationId&&row.subject===review.subject&&row.expectedRevision===review.snapshot.revision&&
    row.expectedState===review.snapshot.state&&row.desiredState===review.desiredState&&row.resultRevision===review.snapshot.revision+1;
}
