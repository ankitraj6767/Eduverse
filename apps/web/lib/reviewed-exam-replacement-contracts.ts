import {createHash} from 'node:crypto';
import {z} from 'zod';
const id=z.uuid().refine(v=>v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(v=>!v.startsWith('0000'));
const time=z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/);
const text=(max:number)=>z.string().min(1).max(max).refine(v=>v.trim()===v&&!/[\p{Cc}\p{Cs}]/u.test(v));
const fp=z.string().regex(/^[a-f0-9]{64}$/);
const zone=text(100);
export const replacementScope=z.strictObject({school:id,original:id});
const intervalFields={examOn:day,startsAt:time,endsAt:time};
const interval=z.strictObject(intervalFields).refine(v=>v.endsAt>v.startsAt);
const examContext=z.strictObject({yearId:id,termId:id,classId:id,subjectId:id,title:text(140),room:text(100).nullable()});
const reviewFields={schoolId:id,originalId:id,scope:examContext,source:interval,target:interval,reviewedTimezone:zone,reviewedSchoolDay:day,fingerprint:fp,operationId:id};
export const exactReview=z.strictObject(reviewFields);
export const exactReceipt=z.strictObject({...reviewFields,replacementId:id});
export const replacementSelection=z.strictObject({scope:replacementScope,review:exactReview});
export const proposeReplacement=z.strictObject({scope:replacementScope,target:interval});
export const confirmReplacement=z.strictObject({...replacementScope.shape,selection:z.string().min(1).max(16000),confirmed:z.literal(true)});
export const checkReplacement=z.strictObject({...replacementScope.shape,selection:z.string().min(1).max(16000)});
export const knownReplacement=z.strictObject({scope:replacementScope,target:interval,reviewedTimezone:zone,reviewedSchoolDay:day,fingerprint:fp,operationId:id});
export type ReplacementScope=z.infer<typeof replacementScope>;
export type ReplacementReview=z.infer<typeof exactReview>;
export type ReplacementReceipt=z.infer<typeof exactReceipt>;
export type ReplacementSelection=z.infer<typeof replacementSelection>;
export type ReplacementTarget=z.infer<typeof interval>;
export type KnownReplacement=z.infer<typeof knownReplacement>;
export type ReplacementOutcome={kind:'recorded';receipt:ReplacementReceipt}|{kind:'unavailable'|'stale'|'uncertain'};
const fail=()=>Error('Unverified exact exam replacement');
const equal=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
const field=(s:string)=>{const bytes=Buffer.from(s,'utf8'),n=Buffer.alloc(4);n.writeInt32BE(bytes.length);return Buffer.concat([n,bytes]);};
const hash=(fields:string[],tail:Buffer[]=[])=>
  createHash('sha256').update(Buffer.concat([...fields.map(field),...tail])).digest();
function uuid(bytes:Buffer){bytes[6]=(bytes[6]&15)|128;bytes[8]=(bytes[8]&63)|128;const h=bytes.subarray(0,16).toString('hex');return h.slice(0,8)+'-'+h.slice(8,12)+'-'+h.slice(12,16)+'-'+h.slice(16,20)+'-'+h.slice(20);}
export function replacementFingerprint(actor:string,r:ReplacementReview){
  const s=r.scope,from=r.source,to=r.target;
  return hash(['eduverse-exam-draft-replacement-v1',actor,r.schoolId,r.originalId,s.yearId,s.termId,s.classId,s.subjectId,s.title,
    from.examOn,from.startsAt,from.endsAt,to.examOn,to.startsAt,to.endsAt,r.reviewedTimezone,r.reviewedSchoolDay],
    [Buffer.from([s.room===null?0:1]),...(s.room===null?[]:[field(s.room)]),Buffer.alloc(8)]).toString('hex');
}
export function replacementId(kind:'operation'|'destination',actor:string,scope:ReplacementScope,payload:string){
  return uuid(hash(['eduverse-exam-draft-replacement-'+kind+'-v1',actor,scope.school,scope.original,payload]));
}
export function verifyReplacementReview(raw:unknown,scope:ReplacementScope,actor:string,target:ReplacementTarget){
  const r=exactReview.parse(raw);
  if(r.schoolId!==scope.school||r.originalId!==scope.original||!equal(r.target,target)||equal(r.source,r.target)||
    r.source.examOn<=r.reviewedSchoolDay||r.target.examOn<=r.reviewedSchoolDay||r.fingerprint!==replacementFingerprint(actor,r)||
    r.operationId!==replacementId('operation',actor,scope,r.fingerprint))throw fail();
  return r;
}
export function verifyReplacementReceipt(raw:unknown,known:KnownReplacement,actor:string,review?:ReplacementReview){
  const r=exactReceipt.parse(raw),{replacementId:dest,...proof}=r;
  const exact=verifyReplacementReview(proof,known.scope,actor,known.target);
  if(r.reviewedTimezone!==known.reviewedTimezone||r.reviewedSchoolDay!==known.reviewedSchoolDay||r.fingerprint!==known.fingerprint||
      r.operationId!==known.operationId||dest===known.scope.original||dest!==replacementId('destination',actor,known.scope,known.operationId)||
      (review&&!equal(exact,review)))throw fail();
  return r;
}
export function knownFromReview(scope:ReplacementScope,r:ReplacementReview):KnownReplacement{
  return {scope,target:r.target,reviewedTimezone:r.reviewedTimezone,reviewedSchoolDay:r.reviewedSchoolDay,fingerprint:r.fingerprint,operationId:r.operationId};
}
export function replacementPath(scope:ReplacementScope){
  const s=replacementScope.parse(scope);return '/api/v1/schools/'+s.school+'/exam-sessions/'+s.original;
}
export function replacementInput(known:KnownReplacement){
  return {targetDay:known.target.examOn,startsAt:known.target.startsAt,endsAt:known.target.endsAt,reviewedTimezone:known.reviewedTimezone,
    reviewedSchoolDay:known.reviewedSchoolDay,expectedFingerprint:known.fingerprint,operationId:known.operationId};
}
export async function runReplacement(selection:ReplacementSelection,actor:string,fresh:()=>Promise<ReplacementReview>,
  receipt:()=>Promise<ReplacementReceipt|null>,submit:()=>Promise<{status:number;body:unknown}>,authorized:()=>Promise<boolean>):Promise<ReplacementOutcome>{
  const {scope,review}=selection,known=knownFromReview(scope,review);
  try{
    if(!await authorized())return {kind:'unavailable'};
    const prior=await receipt();
    if(prior!==null)return await authorized()?{kind:'recorded',receipt:verifyReplacementReceipt(prior,known,actor,review)}:{kind:'uncertain'};
    let current:ReplacementReview;
    try{current=verifyReplacementReview(await fresh(),scope,actor,review.target);}catch{return {kind:'stale'};}
    if(!equal(current,review))return {kind:'stale'};
    if(!await authorized())return {kind:'unavailable'};
    let result:{status:number;body:unknown};
    try{result=await submit();}catch{
      const recovered=await receipt();
      return recovered!==null&&await authorized()?{kind:'recorded',receipt:verifyReplacementReceipt(recovered,known,actor,review)}:{kind:'uncertain'};
    }
    if(![200,201].includes(result.status))return {kind:'uncertain'};
    // A malformed claimed success remains neutral, not a transport-loss case.
    const received=verifyReplacementReceipt(result.body,known,actor,review);
    const saved=await receipt();
    if(saved===null||!equal(received,verifyReplacementReceipt(saved,known,actor,review))||!await authorized())return {kind:'uncertain'};
    return {kind:'recorded',receipt:received};
  }catch{return {kind:'uncertain'};}
}
