import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {newSubjectSchema,newTermSchema} from './curriculum-contracts.ts';

export const curriculumCreateId=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/)
  .refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const date=z.iso.date().refine(v=>v>='1900-01-01');
const label=z.string().min(1).max(100);
const epochId=z.string().regex(/^[a-f0-9]{32}$/);
export const curriculumCreateScope=z.strictObject({school:curriculumCreateId,year:curriculumCreateId});
export const curriculumCreateYear=z.strictObject({id:curriculumCreateId,label,startsOn:date,endsOn:date}).refine(v=>v.startsOn<=v.endsOn);
export const curriculumCreateDraft=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.literal('term'),fields:newTermSchema}),
  z.strictObject({kind:z.literal('subject'),fields:newSubjectSchema}),
]);
const reviewedSelection=z.strictObject({scope:curriculumCreateScope,year:curriculumCreateYear,draft:curriculumCreateDraft});
export type CurriculumCreateScope=z.output<typeof curriculumCreateScope>;
export type CurriculumCreateDraft=z.output<typeof curriculumCreateDraft>;
export type CurriculumCreateSelection=z.output<typeof reviewedSelection>;
export const curriculumTermRecord=z.strictObject({id:curriculumCreateId,label,startsOn:date,endsOn:date}).refine(v=>v.startsOn<=v.endsOn);
export const curriculumSubjectRecord=z.strictObject({id:curriculumCreateId,label,code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/)});
export type CurriculumCreateRecord=z.output<typeof curriculumTermRecord>|z.output<typeof curriculumSubjectRecord>;
const javaSpace=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008\u200a\u2028\u2029\u205f\u3000]+$/gu;
export function storedCurriculumFields(draft:CurriculumCreateDraft){
  const label=draft.fields.label.replace(javaSpace,'');
  return draft.kind==='term'?{kind:'term' as const,label,startsOn:draft.fields.startsOn,endsOn:draft.fields.endsOn}:
    {kind:'subject' as const,label,code:draft.fields.code.toUpperCase()};
}
export function validCurriculumDraft(selection:CurriculumCreateSelection){
  const fields=storedCurriculumFields(selection.draft);
  return selection.year.id===selection.scope.year&&fields.label.length>0&&!/[\ud800-\udfff\ufffd]/u.test(selection.draft.fields.label)&&
    (fields.kind==='subject'||(fields.startsOn>=selection.year.startsOn&&fields.endsOn<=selection.year.endsOn));
}
export function sameCurriculumYear(a:CurriculumCreateSelection['year'],b:CurriculumCreateSelection['year']){
  return a.id===b.id&&a.label===b.label&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn;
}
export function matchesCreatedRecord(draft:CurriculumCreateDraft,row:CurriculumCreateRecord){
  const fields=storedCurriculumFields(draft);
  return fields.label===row.label&&(fields.kind==='term'?'startsOn' in row&&row.startsOn===fields.startsOn&&row.endsOn===fields.endsOn:
    'code' in row&&row.code===fields.code);
}
export function sameCurriculumRecord(a:CurriculumCreateRecord,b:CurriculumCreateRecord){
  return a.id===b.id&&a.label===b.label&&('startsOn' in a?'startsOn' in b&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn:
    'code' in b&&a.code===b.code);
}
const issuer='eduverse-web',audience='eduverse-review-curriculum-create-v1',ttl='10m';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const opaque=()=>randomBytes(16).toString('hex');
const claimSchema=z.strictObject({binding:z.string().regex(/^[a-f0-9]{64}$/),selection:reviewedSelection,epoch:epochId,attemptId:epochId});
type Attempt=z.output<typeof claimSchema>;
// Process-local only: the native unique constraint remains final across
// processes, sessions and devices. No raw names, codes or IDs in this map.
type Fence={epoch:string;pending:string|null;idleUntil:number};
const registry=globalThis as typeof globalThis&{eduverseCurriculumCreateFenceV1?:Map<string,Fence>};
const fences=registry.eduverseCurriculumCreateFenceV1??=new Map<string,Fence>(),idleTtl=20*60_000;
const fenceKey=(token:string,s:CurriculumCreateSelection)=>{
  const fields=storedCurriculumFields(s.draft);
  return createHash('sha256').update(JSON.stringify([binding(token),s.scope.school,s.scope.year,fields.kind,
    fields.kind==='term'?fields.label:fields.code])).digest('hex');
};
function state(key:string,now=Date.now()):Fence|null{
  for(const [k,v] of fences)if(v.pending===null&&v.idleUntil<=now)fences.delete(k);
  const current=fences.get(key);
  if(current){if(current.pending===null)current.idleUntil=now+idleTtl;return current;}
  if(fences.size>=8192)return null;
  const created={epoch:opaque(),pending:null,idleUntil:now+idleTtl};fences.set(key,created);return created;
}
export function curriculumCreateEpoch(token:string,s:CurriculumCreateSelection){
  const current=state(fenceKey(token,s));return current&&current.pending===null?current.epoch:null;
}
export async function sealCurriculumCreate(key:Uint8Array,token:string,selection:CurriculumCreateSelection,epoch:string){
  if(!validCurriculumDraft(selection)||curriculumCreateEpoch(token,selection)!==epoch)throw Error('Reviewed creation changed');
  return new EncryptJWT(claimSchema.parse({binding:binding(token),selection,epoch,attemptId:opaque()}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openCurriculumCreate(key:Uint8Array,token:string,scope:CurriculumCreateScope,sealed:string){
  if(sealed.length>4000)return null;
  try{
    const {payload}=await jwtDecrypt(sealed,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    // JOSE verifies its own registered claims. Keep the application claims strict
    // without rejecting the registered metadata added by our own sealer.
    const {iss,aud,iat,exp,...custom}=payload;
    if(iss!==issuer||aud!==audience||typeof iat!=='number'||typeof exp!=='number'||
      !Number.isSafeInteger(iat)||!Number.isSafeInteger(exp)||iat<0||exp<=iat)return null;
    const data=claimSchema.parse(custom);
    return data.binding===binding(token)&&data.selection.scope.school===scope.school&&data.selection.scope.year===scope.year&&
      validCurriculumDraft(data.selection)?data:null;
  }catch{return null;}
}
export function claimCurriculumCreate(token:string,attempt:Attempt){
  const current=state(fenceKey(token,attempt.selection));
  if(!current||current.pending!==null||current.epoch!==attempt.epoch)return false;
  current.pending=attempt.attemptId;current.epoch=opaque();return true;
}
export function finishCurriculumCreate(token:string,attempt:Attempt){
  const current=fences.get(fenceKey(token,attempt.selection));
  if(!current||current.pending!==attempt.attemptId)return false;
  current.pending=null;current.idleUntil=Date.now()+idleTtl;return true;
}
// Only explicit definitive denial or verified returned-ID record can finish a
// sent attempt. No TTL for pending, no automatic resend or guessed receipt.
