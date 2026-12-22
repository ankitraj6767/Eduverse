import {z} from 'zod';
const id=z.uuid().refine(s=>s===s.toLowerCase()&&s!=='00000000-0000-0000-0000-000000000000');
export const staffIntakeNonce=z.uuid().refine(s=>s===s.toLowerCase()&&/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(s));
const label=z.string().min(1).max(100).refine(s=>s.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(s));
const stage=z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
const reference=z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/);
const fingerprint=z.string().regex(/^[a-f0-9]{64}$/);
// Native Java Character.isWhitespace (not JS trim's NBSP/BOM semantics).
const javaStrip=(s:string)=>s.replace(/^[\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu,'');
const name=z.string().min(1).max(160).refine(s=>!/[\p{Cc}\p{Cs}]/u.test(s)&&javaStrip(s).length>0);
export const staffIntakeInput=z.strictObject({reference,applicantName:name.transform(javaStrip)});
export const staffIntakePipeline=z.strictObject({id,label});
export const staffIntakeScope=z.strictObject({school:id,pipelineId:id,pipelineLabel:label,entryStage:stage,entryStageLabel:label});
export type StaffIntakeScope=z.output<typeof staffIntakeScope>;
export const staffIntakeAvailability=z.strictObject({schoolId:id,pipelineId:id,entryStage:stage,entryStageLabel:label});
export type StaffIntakeAvailability=z.output<typeof staffIntakeAvailability>;
export const staffIntakeReview=z.strictObject({schoolId:id,pipelineId:id,pipelineLabel:label,entryStage:stage,entryStageLabel:label,
  reference,applicantName:name.refine(s=>s===javaStrip(s)),expectedFingerprint:fingerprint,operationId:staffIntakeNonce});
export type StaffIntakeReview=z.output<typeof staffIntakeReview>;
export const staffIntakeReceipt=z.strictObject({schoolId:id,pipelineId:id,caseId:id,recordedEntryStage:stage,recordedRevision:z.literal(0),operationId:staffIntakeNonce});
export type StaffIntakeReceipt=z.output<typeof staffIntakeReceipt>;
export const staffIntakeEnvelope=z.strictObject({scope:staffIntakeScope,review:staffIntakeReview}).refine(v=>matchesStaffIntakeReview(v.scope,v.review));
export type StaffIntakeEnvelope=z.output<typeof staffIntakeEnvelope>;
export function canReviewStaffIntake(permissions:readonly string[]){return permissions.includes('admissions.read')&&permissions.includes('admissions.intake');}
export function matchesStaffIntakeAvailability(scope:StaffIntakeScope,available:StaffIntakeAvailability){
  return available.schoolId===scope.school&&available.pipelineId===scope.pipelineId&&available.entryStage===scope.entryStage&&available.entryStageLabel===scope.entryStageLabel;
}
export function matchesStaffIntakeReview(scope:StaffIntakeScope,review:StaffIntakeReview,input?:z.output<typeof staffIntakeInput>){
  return matchesStaffIntakeAvailability(scope,review)&&review.pipelineLabel===scope.pipelineLabel&&
    (!input||review.applicantName===input.applicantName&&review.reference===input.reference);
}
export function matchesStaffIntakeReceipt(scope:StaffIntakeScope,operation:string,receipt:StaffIntakeReceipt){
  return receipt.schoolId===scope.school&&receipt.pipelineId===scope.pipelineId&&receipt.recordedEntryStage===scope.entryStage&&receipt.operationId===operation;
}
export function staffIntakePath(school:string,pipeline:string){return '/api/v1/schools/'+id.parse(school)+'/admission-pipelines/'+id.parse(pipeline)+'/staff-intake';}
export type StaffIntakeResult={kind:'idle'|'invalid'|'unavailable'|'uncertain'}|{kind:'recorded';receipt:StaffIntakeReceipt};
export async function runStaffIntake(envelope:StaffIntakeEnvelope,current:()=>Promise<boolean>,available:()=>Promise<StaffIntakeAvailability>,
  submit:()=>Promise<StaffIntakeReceipt>,recover:()=>Promise<StaffIntakeReceipt>):Promise<StaffIntakeResult>{
  const {scope,review}=staffIntakeEnvelope.parse(envelope);
  try{
    if(!await current()||!matchesStaffIntakeAvailability(scope,await available())||!await current())return {kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
  try{
    // Review's random operation is retained; re-review would create a different
    // nonce. The native confirm recomputes the exact reviewed private payload.
    const sent=await submit();
    if(!matchesStaffIntakeReceipt(scope,review.operationId,sent)||!await current())return {kind:'uncertain'};
    const saved=await recover();
    if(!matchesStaffIntakeReceipt(scope,review.operationId,saved)||saved.caseId!==sent.caseId||!await current()||
      !matchesStaffIntakeAvailability(scope,await available())||!await current())return {kind:'uncertain'};
    return {kind:'recorded',receipt:saved};
  }catch{return {kind:'uncertain'};}
}
