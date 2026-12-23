import {z} from 'zod';
import {createHash} from 'node:crypto';
import {calendarDay} from './calendar-event-contracts.ts';
import type {ConfigurationComparison} from './academic-configuration-comparison-contracts.ts';

const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const label=(max:number)=>z.string().min(1).max(max).refine(s=>s.trim()===s&&s.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(s));
const fingerprint=z.string().length(64).regex(/^[a-f0-9]{64}$/);
export const catalogueCopyScope=z.strictObject({school:id,sourceYearId:id,targetYearId:id}).refine(s=>s.sourceYearId!==s.targetYearId);
export type CatalogueCopyScope=z.output<typeof catalogueCopyScope>;
const year=z.strictObject({id,label:label(100),startsOn:calendarDay,endsOn:calendarDay}).refine(y=>y.startsOn<=y.endsOn);
const ordered=(values:string[])=>values.every((value,i)=>i===0||values[i-1]<value);
const distinct=(values:string[])=>new Set(values).size===values.length;
const timezone=z.string().min(1).max(100).refine(s=>s.trim()===s&&!/[\p{Cc}\p{Cs}]/u.test(s));
const term=z.strictObject({id,label:label(100),startsOn:calendarDay,endsOn:calendarDay}).refine(t=>t.startsOn<=t.endsOn);
export const termOptions=z.strictObject({schoolId:id,source:year,target:year,reviewedSchoolDay:calendarDay,
  reviewedTimezone:timezone,terms:z.array(term).min(1).max(100)}).refine(v=>v.source.id!==v.target.id&&v.source.endsOn<v.target.startsOn&&
  v.reviewedSchoolDay<v.target.startsOn&&ordered(v.terms.map(t=>t.id))&&distinct(v.terms.map(t=>t.label))&&
  v.terms.every(t=>t.startsOn>=v.source.startsOn&&t.endsOn<=v.source.endsOn));
export type TermOptions=z.output<typeof termOptions>;
const date=z.strictObject({sourceTermId:id,startsOn:calendarDay,endsOn:calendarDay}).refine(t=>t.startsOn<=t.endsOn);
function nonOverlap(rows:{startsOn:string;endsOn:string}[]){
  const dates=[...rows].sort((a,b)=>a.startsOn.localeCompare(b.startsOn));
  return dates.every((t,i)=>i===0||dates[i-1].endsOn<t.startsOn);
}
export const termPlan=z.strictObject({terms:z.array(date).min(1).max(100)}).refine(v=>distinct(v.terms.map(t=>t.sourceTermId))&&nonOverlap(v.terms));
export type TermPlan=z.output<typeof termPlan>;
const row=z.strictObject({sourceTermId:id,label:label(100),sourceStartsOn:calendarDay,sourceEndsOn:calendarDay,startsOn:calendarDay,endsOn:calendarDay})
  .refine(t=>t.sourceStartsOn<=t.sourceEndsOn&&t.startsOn<=t.endsOn);
export const catalogueCopyReview=z.strictObject({schoolId:id,source:year,target:year,reviewedSchoolDay:calendarDay,reviewedTimezone:timezone,
  expectedFingerprint:fingerprint,operationId:id,terms:z.array(row).min(1).max(100)})
  .refine(v=>v.source.id!==v.target.id&&v.source.endsOn<v.target.startsOn&&v.reviewedSchoolDay<v.target.startsOn&&
    ordered(v.terms.map(t=>t.sourceTermId))&&distinct(v.terms.map(t=>t.label))&&nonOverlap(v.terms)&&
    v.terms.every(t=>t.sourceStartsOn>=v.source.startsOn&&t.sourceEndsOn<=v.source.endsOn&&t.startsOn>=v.target.startsOn&&t.endsOn<=v.target.endsOn));
export type CatalogueCopyReview=z.output<typeof catalogueCopyReview>;
export const catalogueCopyEnvelope=z.strictObject({scope:catalogueCopyScope,review:catalogueCopyReview})
  .refine(v=>matchesCatalogueReview(v.scope,v.review));
export type CatalogueCopyEnvelope=z.output<typeof catalogueCopyEnvelope>;
export const catalogueCopyRecovery=z.strictObject({reviewedSchoolDay:calendarDay,reviewedTimezone:timezone,expectedFingerprint:fingerprint,operationId:id});
export type CatalogueCopyRecovery=z.output<typeof catalogueCopyRecovery>;
const recorded=z.strictObject({sourceTermId:id,generatedTermId:id,label:label(100),sourceStartsOn:calendarDay,sourceEndsOn:calendarDay,
  startsOn:calendarDay,endsOn:calendarDay}).refine(t=>t.sourceStartsOn<=t.sourceEndsOn&&t.startsOn<=t.endsOn);
export const catalogueCopyReceipt=z.strictObject({schoolId:id,sourceYearId:id,targetYearId:id,reviewedSchoolDay:calendarDay,reviewedTimezone:timezone,
  expectedFingerprint:fingerprint,operationId:id,recordedTerms:z.array(recorded).min(1).max(100)})
  .refine(v=>v.sourceYearId!==v.targetYearId&&ordered(v.recordedTerms.map(t=>t.sourceTermId))&&distinct(v.recordedTerms.map(t=>t.label))&&
    distinct(v.recordedTerms.flatMap(t=>[t.sourceTermId,t.generatedTermId]))&&nonOverlap(v.recordedTerms));
export type CatalogueCopyReceipt=z.output<typeof catalogueCopyReceipt>;
export function planFromReview(review:CatalogueCopyReview):TermPlan{
  return {terms:review.terms.map(({sourceTermId,startsOn,endsOn})=>({sourceTermId,startsOn,endsOn}))};
}
export function matchesOptions(scope:CatalogueCopyScope,options:TermOptions){
  return scope.school===options.schoolId&&scope.sourceYearId===options.source.id&&scope.targetYearId===options.target.id;
}
// A summary has no term IDs. Match the complete source tuple set and both
// exact year windows; only the native options provide IDs for later review.
export function matchesTermOptionsComparison(options:TermOptions,comparison:ConfigurationComparison){
  const sameYear=(a:TermOptions['source'],b:ConfigurationComparison['source'])=>
    a.id===b.id&&a.label===b.label&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn;
  return options.schoolId===comparison.schoolId&&sameYear(options.source,comparison.source)&&sameYear(options.target,comparison.target)&&
    options.terms.length===comparison.terms.length&&comparison.terms.every(row=>row.status==='SOURCE_ONLY'&&
      row.targetStartsOn==null&&row.targetEndsOn==null&&options.terms.some(term=>term.label===row.label&&
        term.startsOn===row.sourceStartsOn&&term.endsOn===row.sourceEndsOn));
}
export function validatesExplicitPlan(options:TermOptions,plan:TermPlan){
  return options.terms.length===plan.terms.length&&plan.terms.every(t=>options.terms.some(o=>o.id===t.sourceTermId)&&
    t.startsOn>=options.target.startsOn&&t.endsOn<=options.target.endsOn);
}
export function matchesExplicitReview(options:TermOptions,plan:TermPlan,review:CatalogueCopyReview){
  return options.schoolId===review.schoolId&&JSON.stringify(options.source)===JSON.stringify(review.source)&&
    JSON.stringify(options.target)===JSON.stringify(review.target)&&options.reviewedSchoolDay===review.reviewedSchoolDay&&
    options.reviewedTimezone===review.reviewedTimezone&&validatesExplicitPlan(options,plan)&&
    review.terms.length===options.terms.length&&review.terms.every((r,i)=>r.sourceTermId===options.terms[i].id&&r.label===options.terms[i].label&&
      r.sourceStartsOn===options.terms[i].startsOn&&r.sourceEndsOn===options.terms[i].endsOn&&
      plan.terms.some(t=>t.sourceTermId===r.sourceTermId&&t.startsOn===r.startsOn&&t.endsOn===r.endsOn));
}
export function canCopyTermCatalogue(permissions:readonly string[]){
  return ['academics.read','academics.manage','academic_rollover.preview'].every(grant=>permissions.includes(grant));
}
export function matchesCatalogueReview(scope:CatalogueCopyScope,review:CatalogueCopyReview){
  return scope.school===review.schoolId&&scope.sourceYearId===review.source.id&&scope.targetYearId===review.target.id;
}
export function recoveryFor(review:CatalogueCopyReview):CatalogueCopyRecovery{
  const {reviewedSchoolDay,reviewedTimezone,expectedFingerprint,operationId}=review;
  return {reviewedSchoolDay,reviewedTimezone,expectedFingerprint,operationId};
}
export function matchesCatalogueReceipt(scope:CatalogueCopyScope,recovery:CatalogueCopyRecovery,receipt:CatalogueCopyReceipt,review?:CatalogueCopyReview){
  return receipt.schoolId===scope.school&&receipt.sourceYearId===scope.sourceYearId&&receipt.targetYearId===scope.targetYearId&&
    receipt.reviewedSchoolDay===recovery.reviewedSchoolDay&&receipt.reviewedTimezone===recovery.reviewedTimezone&&
    receipt.expectedFingerprint===recovery.expectedFingerprint&&receipt.operationId===recovery.operationId&&
    (!review||receipt.recordedTerms.length===review.terms.length&&receipt.recordedTerms.every((r,i)=>{
      const t=review.terms[i];return r.sourceTermId===t.sourceTermId&&r.label===t.label&&r.sourceStartsOn===t.sourceStartsOn&&
        r.sourceEndsOn===t.sourceEndsOn&&r.startsOn===t.startsOn&&r.endsOn===t.endsOn;
    }));
}
// Match ReviewedAcademicTermCatalogueCopyService's Java DataOutputStream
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
  for(const f of ['eduverse-academic-term-catalogue-plan-v1:'+kind,actor,s.school,s.sourceYearId,s.targetYearId])h.update(field(f));
  for(const f of fields)h.update(f);
  return h.digest();
}
export function catalogueNativeFingerprint(actor:string,scope:CatalogueCopyScope,review:Pick<CatalogueCopyReview,'reviewedSchoolDay'|'reviewedTimezone'|'source'|'target'|'terms'>){
  const fields=[field(review.reviewedSchoolDay),field(review.reviewedTimezone)];
  for(const year of [review.source,review.target])for(const value of [year.id,year.label,year.startsOn,year.endsOn])fields.push(field(value));
  const count=Buffer.alloc(4);count.writeInt32BE(review.terms.length);fields.push(count);
  for(const row of review.terms)for(const value of [row.sourceTermId,row.label,row.sourceStartsOn,row.sourceEndsOn,row.startsOn,row.endsOn])fields.push(field(value));
  fields.push(field('EMPTY_TARGET_TERM_CATALOGUE'));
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
export function catalogueNativeDestination(actor:string,scope:CatalogueCopyScope,operation:string,sourceTerm:string){
  return catalogueNativeId('destination',actor,scope,id.parse(operation),id.parse(sourceTerm));
}
export function provesNativeCatalogueReview(actor:string,scope:CatalogueCopyScope,review:CatalogueCopyReview){
  return matchesCatalogueReview(scope,review)&&review.expectedFingerprint===catalogueNativeFingerprint(actor,scope,review)&&
    review.operationId===catalogueNativeOperation(actor,scope,review.expectedFingerprint);
}
export function provesNativeCatalogueReceipt(actor:string,scope:CatalogueCopyScope,recovery:CatalogueCopyRecovery,receipt:CatalogueCopyReceipt,review?:CatalogueCopyReview){
  return matchesCatalogueReceipt(scope,recovery,receipt,review)&&(!review||provesNativeCatalogueReview(actor,scope,review))&&
    recovery.operationId===catalogueNativeOperation(actor,scope,recovery.expectedFingerprint)&&
    receipt.recordedTerms.every(row=>row.generatedTermId===catalogueNativeDestination(actor,scope,recovery.operationId,row.sourceTermId));
}

export function sameCatalogueReview(a:CatalogueCopyReview,b:CatalogueCopyReview){return JSON.stringify(a)===JSON.stringify(b);}
export function sameCatalogueReceipt(a:CatalogueCopyReceipt,b:CatalogueCopyReceipt){return JSON.stringify(a)===JSON.stringify(b);}
export function catalogueCopyPath(raw:CatalogueCopyScope){
  const scope=catalogueCopyScope.parse(raw);
  return '/api/v1/schools/'+scope.school+'/academic-years/'+scope.sourceYearId+'/term-catalogue-plan/'+scope.targetYearId;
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
