import {z} from 'zod';
import {createHash} from 'node:crypto';
import {calendarDay} from './calendar-event-contracts.ts';
import type {ConfigurationComparison} from './academic-configuration-comparison-contracts.ts';

const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const label=(max:number)=>z.string().min(1).max(max).refine(s=>s.trim()===s&&s.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(s));
const fingerprint=z.string().length(64).regex(/^[a-f0-9]{64}$/);
const code=z.string().max(24).regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/).refine(v=>!/[^A-Z0-9_-]/.test(v));
export const catalogueCopyScope=z.strictObject({school:id,sourceYearId:id,targetYearId:id}).refine(s=>s.sourceYearId!==s.targetYearId);
export type CatalogueCopyScope=z.output<typeof catalogueCopyScope>;
const year=z.strictObject({id,label:label(100),startsOn:calendarDay,endsOn:calendarDay}).refine(y=>y.startsOn<=y.endsOn);
const sourceSubject=z.strictObject({id,code,label:label(100)});
const ordered=(values:string[])=>values.every((value,i)=>i===0||values[i-1]<value);
const distinct=(values:string[])=>new Set(values).size===values.length;
export const catalogueCopyReview=z.strictObject({schoolId:id,source:year,target:year,reviewedSchoolDay:calendarDay,
  expectedFingerprint:fingerprint,operationId:id,subjects:z.array(sourceSubject).min(1).max(400)})
  .refine(v=>v.source.id!==v.target.id&&v.source.endsOn<v.target.startsOn&&v.reviewedSchoolDay<v.target.startsOn&&
    ordered(v.subjects.map(c=>c.id))&&distinct(v.subjects.map(c=>c.code)));
export type CatalogueCopyReview=z.output<typeof catalogueCopyReview>;
export const catalogueCopyEnvelope=z.strictObject({scope:catalogueCopyScope,review:catalogueCopyReview})
  .refine(v=>matchesCatalogueReview(v.scope,v.review));
export type CatalogueCopyEnvelope=z.output<typeof catalogueCopyEnvelope>;
export const catalogueCopyRecovery=z.strictObject({reviewedSchoolDay:calendarDay,expectedFingerprint:fingerprint,operationId:id});
export type CatalogueCopyRecovery=z.output<typeof catalogueCopyRecovery>;
const recordedSubject=z.strictObject({sourceSubjectId:id,generatedSubjectId:id,code,label:label(100)});
export const catalogueCopyReceipt=z.strictObject({schoolId:id,sourceYearId:id,targetYearId:id,reviewedSchoolDay:calendarDay,
  expectedFingerprint:fingerprint,operationId:id,recordedSubjects:z.array(recordedSubject).min(1).max(400)})
  .refine(v=>v.sourceYearId!==v.targetYearId&&ordered(v.recordedSubjects.map(c=>c.sourceSubjectId))&&
    distinct(v.recordedSubjects.map(c=>c.generatedSubjectId))&&distinct(v.recordedSubjects.map(c=>c.code))&&
    distinct(v.recordedSubjects.flatMap(c=>[c.sourceSubjectId,c.generatedSubjectId])));
export type CatalogueCopyReceipt=z.output<typeof catalogueCopyReceipt>;
export function canCopySubjectCatalogue(permissions:readonly string[]){
  return ['academics.read','academics.manage','academic_rollover.preview'].every(grant=>permissions.includes(grant));
}
export function matchesCatalogueReview(scope:CatalogueCopyScope,review:CatalogueCopyReview){
  return scope.school===review.schoolId&&scope.sourceYearId===review.source.id&&scope.targetYearId===review.target.id;
}
export function matchesCatalogueComparison(review:CatalogueCopyReview,comparison:ConfigurationComparison){
  return matchesCatalogueReview({school:comparison.schoolId,sourceYearId:comparison.source.id,targetYearId:comparison.target.id},review)&&
    JSON.stringify(review.source)===JSON.stringify(comparison.source)&&JSON.stringify(review.target)===JSON.stringify(comparison.target)&&
    comparison.subjects.length===review.subjects.length&&comparison.subjects.every(row=>row.status==='SOURCE_ONLY')&&
    JSON.stringify(comparison.subjects.map(c=>JSON.stringify([c.code,c.sourceLabel])).sort())===
      JSON.stringify(review.subjects.map(c=>JSON.stringify([c.code,c.label])).sort());
}
export function recoveryFor(review:CatalogueCopyReview):CatalogueCopyRecovery{
  return {reviewedSchoolDay:review.reviewedSchoolDay,expectedFingerprint:review.expectedFingerprint,operationId:review.operationId};
}
export function matchesCatalogueReceipt(scope:CatalogueCopyScope,recovery:CatalogueCopyRecovery,receipt:CatalogueCopyReceipt,review?:CatalogueCopyReview){
  return receipt.schoolId===scope.school&&receipt.sourceYearId===scope.sourceYearId&&receipt.targetYearId===scope.targetYearId&&
    receipt.reviewedSchoolDay===recovery.reviewedSchoolDay&&receipt.expectedFingerprint===recovery.expectedFingerprint&&receipt.operationId===recovery.operationId&&
    (!review||receipt.recordedSubjects.length===review.subjects.length&&receipt.recordedSubjects.every((row,i)=>
      row.sourceSubjectId===review.subjects[i].id&&row.code===review.subjects[i].code&&row.label===review.subjects[i].label));
}
// Match ReviewedAcademicSubjectCatalogueCopyService's Java DataOutputStream
// precisely. The actor is the current server-side authenticated token's sub.
function field(value:string){
  // The native derived UUID has one deliberately empty final field.
  if([...value].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw Error('Invalid exact catalogue field');
  const bytes=Buffer.from(value,'utf8'),length=Buffer.alloc(4);length.writeInt32BE(bytes.length);
  return Buffer.concat([length,bytes]);
}
function catalogueDigest(kind:string,actor:string,scope:CatalogueCopyScope,fields:Buffer[]){
  if(!actor.trim()||actor.length>255||[...actor].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw Error('Invalid authenticated actor');
  const s=catalogueCopyScope.parse(scope),h=createHash('sha256');
  for(const f of ['eduverse-academic-subject-catalogue-copy-v1:'+kind,actor,s.school,s.sourceYearId,s.targetYearId])h.update(field(f));
  for(const f of fields)h.update(f);
  return h.digest();
}
export function catalogueNativeFingerprint(actor:string,scope:CatalogueCopyScope,review:Pick<CatalogueCopyReview,'reviewedSchoolDay'|'source'|'target'|'subjects'>){
  const fields=[field(review.reviewedSchoolDay)];
  for(const year of [review.source,review.target])for(const value of [year.id,year.label,year.startsOn,year.endsOn])fields.push(field(value));
  const count=Buffer.alloc(4);count.writeInt32BE(review.subjects.length);fields.push(count);
  for(const row of review.subjects)for(const value of [row.id,row.code,row.label])fields.push(field(value));
  fields.push(field('EMPTY_TARGET_SUBJECT_CATALOGUE'));
  return catalogueDigest('review',actor,scope,fields).toString('hex');
}
function catalogueNativeId(kind:string,actor:string,scope:CatalogueCopyScope,a:string,b:string){
  const d=catalogueDigest(kind,actor,scope,[field(a),field(b)]);
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;
  const hex=d.subarray(0,16).toString('hex');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
export function catalogueNativeOperation(actor:string,scope:CatalogueCopyScope,fingerprintValue:string){
  return catalogueNativeId('operation',actor,scope,fingerprint.parse(fingerprintValue),'');
}
export function catalogueNativeDestination(actor:string,scope:CatalogueCopyScope,operation:string,sourceSubject:string){
  return catalogueNativeId('destination',actor,scope,id.parse(operation),id.parse(sourceSubject));
}
export function provesNativeCatalogueReview(actor:string,scope:CatalogueCopyScope,review:CatalogueCopyReview){
  return matchesCatalogueReview(scope,review)&&review.expectedFingerprint===catalogueNativeFingerprint(actor,scope,review)&&
    review.operationId===catalogueNativeOperation(actor,scope,review.expectedFingerprint);
}
export function provesNativeCatalogueReceipt(actor:string,scope:CatalogueCopyScope,recovery:CatalogueCopyRecovery,receipt:CatalogueCopyReceipt,review?:CatalogueCopyReview){
  return matchesCatalogueReceipt(scope,recovery,receipt,review)&&(!review||provesNativeCatalogueReview(actor,scope,review))&&
    recovery.operationId===catalogueNativeOperation(actor,scope,recovery.expectedFingerprint)&&
    receipt.recordedSubjects.every(row=>row.generatedSubjectId===catalogueNativeDestination(actor,scope,recovery.operationId,row.sourceSubjectId));
}

export function sameCatalogueReview(a:CatalogueCopyReview,b:CatalogueCopyReview){return JSON.stringify(a)===JSON.stringify(b);}
export function sameCatalogueReceipt(a:CatalogueCopyReceipt,b:CatalogueCopyReceipt){return JSON.stringify(a)===JSON.stringify(b);}
export function catalogueCopyPath(raw:CatalogueCopyScope){
  const scope=catalogueCopyScope.parse(raw);
  return '/api/v1/schools/'+scope.school+'/academic-years/'+scope.sourceYearId+'/subject-catalogue-copy/'+scope.targetYearId;
}

export type CatalogueCopyResult={kind:'idle'|'invalid'|'unavailable'|'uncertain'}|{kind:'recorded';receipt:CatalogueCopyReceipt};
export async function runCatalogueCopy(envelope:CatalogueCopyEnvelope,authorized:()=>Promise<boolean>,
  review:()=>Promise<CatalogueCopyReview>,send:()=>Promise<CatalogueCopyReceipt>,observe:()=>Promise<CatalogueCopyReceipt>):Promise<CatalogueCopyResult>{
  const {scope,review:expected}=catalogueCopyEnvelope.parse(envelope),recovery=recoveryFor(expected);
  try{
    if(!await authorized()||!sameCatalogueReview(expected,await review())||!await authorized())return {kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
  try{
    // Exactly one explicitly confirmed mutation. An interrupted or invalid
    // response is never retried and is not a positive receipt.
    const posted=await send();
    if(!matchesCatalogueReceipt(scope,recovery,posted,expected)||!await authorized())return {kind:'uncertain'};
    const observed=await observe();
    if(!matchesCatalogueReceipt(scope,recovery,observed,expected)||!sameCatalogueReceipt(posted,observed)||!await authorized())
      return {kind:'uncertain'};
    return {kind:'recorded',receipt:observed};
  }catch{return {kind:'uncertain'};}
}
