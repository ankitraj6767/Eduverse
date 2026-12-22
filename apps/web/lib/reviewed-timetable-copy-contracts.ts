import {createHash} from 'node:crypto';
import {z} from 'zod';

const id=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const date=z.iso.date();
const clock=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const fingerprint=z.string().regex(/^[0-9a-f]{64}$/);
const label=z.string().min(1).max(100);
export const copyClass=z.strictObject({school:id,year:id,cls:id});
export type CopyClass=z.output<typeof copyClass>;
export const copyScope=copyClass.extend({source:id,target:id}).refine(v=>v.source!==v.target);
export type CopyScope=z.output<typeof copyScope>;
export const copyQuery=z.strictObject({year:id,class:id,source:id.optional(),target:id.optional()})
  .refine(v=>(v.source===undefined)===(v.target===undefined)&&(!v.source||v.source!==v.target));
export const copyTerm=z.strictObject({id,label,startsOn:date,endsOn:date}).refine(v=>v.startsOn<=v.endsOn);
export const copyTerms=z.array(copyTerm).max(100).refine(rows=>new Set(rows.map(r=>r.id)).size===rows.length);
const period=z.strictObject({id,subjectId:id,subjectCode:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/),
  subjectLabel:label,weekday:z.number().int().min(1).max(7),startsAt:clock,endsAt:clock,room:z.string().max(100).nullable()})
  .refine(v=>v.startsAt<v.endsAt);
const periods=z.array(period).min(1).max(50).refine(rows=>new Set(rows.map(r=>r.id)).size===rows.length);
export const copyReview=z.strictObject({source:copyTerm,target:copyTerm,sourcePeriods:periods,fingerprint,
  alreadyRecorded:z.boolean(),targetContainsOtherPeriods:z.boolean()})
  .refine(v=>v.source.id!==v.target.id&&(v.alreadyRecorded||!v.targetContainsOtherPeriods));
export type CopyReview=z.output<typeof copyReview>;
export const copyReceipt=z.strictObject({sourceTermId:id,targetTermId:id,recordedPeriods:periods,targetContainsOtherPeriods:z.boolean()});
export type CopyReceipt=z.output<typeof copyReceipt>;
export const reviewEnvelope=z.strictObject({scope:copyScope,review:copyReview});
export type ReviewEnvelope=z.output<typeof reviewEnvelope>;
export function canCopyTimetable(grants:readonly string[]){return grants.includes('academics.read')&&grants.includes('academics.manage');}
export function copyPath(raw:CopyClass,selection?:{source:string;target:string}){
  const s=copyClass.parse(raw);
  return '/workspace/'+s.school+'/academics/timetable-copy?'+new URLSearchParams({year:s.year,class:s.cls,...selection});
}
export function copyApiPath(raw:CopyScope){
  const s=copyScope.parse(raw);
  return '/api/v1/schools/'+s.school+'/academic-years/'+s.year+'/classes/'+s.cls+'/terms/'+s.target+'/timetable-copy';
}
export function exactCopyReview(raw:unknown,scope:CopyScope){
  const review=copyReview.parse(raw);
  if(review.source.id!==scope.source||review.target.id!==scope.target)throw Error('Unverified timetable scope');
  // Native rows use weekday, start minute, then UUID ordering. A class
  // cannot have two overlapping periods in the same exact term.
  const key=(r:CopyReview['sourcePeriods'][number])=>[r.weekday,r.startsAt,r.id].join('|');
  if(review.sourcePeriods.some((r,i)=>i>0&&key(review.sourcePeriods[i-1])>=key(r)))throw Error('Unverified source order');
  return review;
}
function same(a:unknown,b:unknown){return JSON.stringify(a)===JSON.stringify(b);}
export function sameCopyBasis(a:CopyReview,b:CopyReview){
  return a.fingerprint===b.fingerprint&&same(a.source,b.source)&&same(a.target,b.target)&&same(a.sourcePeriods,b.sourcePeriods);
}
export function recordedId(fingerprint:string,sourceId:string){
  const bytes=createHash('sha256').update('eduverse-timetable-term-copy-id-v1:'+fingerprint+':'+sourceId,'ascii').digest();
  bytes[6]=(bytes[6]&15)|128;bytes[8]=(bytes[8]&63)|128;
  const hex=bytes.subarray(0,16).toString('hex');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
export function exactCopyReceipt(raw:unknown,status:number,scope:CopyScope,review:CopyReview){
  const receipt=copyReceipt.parse(raw);
  const expected=review.sourcePeriods.map(row=>({...row,id:recordedId(review.fingerprint,row.id)}));
  if(![200,201].includes(status)||receipt.sourceTermId!==scope.source||receipt.targetTermId!==scope.target||
    !same(receipt.recordedPeriods,expected)||(status===201&&receipt.targetContainsOtherPeriods))throw Error('Unverified copy receipt');
  return receipt;
}
export type CopyOutcome={kind:'verified';count:number;otherPeriods:boolean}|{kind:'uncertain'|'stale'|'unavailable'};
export async function runReviewedCopy(input:ReviewEnvelope,read:()=>Promise<CopyReview>,
  submit:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>):Promise<CopyOutcome>{
  if(input.review.alreadyRecorded||input.review.targetContainsOtherPeriods)return {kind:'stale'};
  let before:CopyReview;
  try{if(!await authorized())return {kind:'unavailable'};before=await read();}
  catch{return {kind:'unavailable'};}
  if(!sameCopyBasis(input.review,before)||before.targetContainsOtherPeriods&&!before.alreadyRecorded)return {kind:'stale'};
  // A same-review historical copy is safely recovered on GET alone; no POST.
  let attempted=false,invalidReceipt=false;
  try{
    if(!before.alreadyRecorded){
      attempted=true;const result=await submit();
      try{exactCopyReceipt(result.body,result.status,input.scope,input.review);}
      catch{invalidReceipt=true;}
    }
  }catch{
    // A transport failure may be a committed write. Never submit again.
    // A separate immutable exact-source read-back is the only recovery.
  }
  try{
    if(!await authorized())return {kind:'uncertain'};
    const after=await read();
    if(!invalidReceipt&&after.alreadyRecorded&&sameCopyBasis(input.review,after)&&await authorized())return {
      kind:'verified',count:after.sourcePeriods.length,otherPeriods:after.targetContainsOtherPeriods};
  }catch{/* unknown must not become an empty or failed target */}
  return {kind:attempted||before.alreadyRecorded?'uncertain':'stale'};
}
