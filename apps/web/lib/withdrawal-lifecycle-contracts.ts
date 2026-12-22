import {z} from 'zod';

export const withdrawalId=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/)
  .refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const withdrawalDay=z.iso.date().refine(value=>value.length===10&&value>='0001-01-01'&&value<='9999-12-31');
const instant=z.string().regex(/^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,9})?Z$/)
  .refine(value=>value===value.trim()&&withdrawalDay.safeParse(value.slice(0,10)).success&&Number.isFinite(Date.parse(value)));
const zone=z.string().min(1).max(64).refine(value=>{
  if(value.trim()!==value||/[\p{Cc}\p{Cs}\p{Cf}]/u.test(value))return false;
  try {new Intl.DateTimeFormat('en',{timeZone:value});return true;} catch{return false;}
});
export const withdrawalScope=z.discriminatedUnion('scope',[
  z.strictObject({schoolId:withdrawalId,studentId:withdrawalId,scope:z.literal('SCHOOL'),yearId:z.null(),classId:z.null()}),
  z.strictObject({schoolId:withdrawalId,studentId:withdrawalId,scope:z.literal('PLACEMENT'),yearId:withdrawalId,classId:withdrawalId}),
]);
export type WithdrawalScope=z.infer<typeof withdrawalScope>;
export const withdrawalRevision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const withdrawalProof=z.string().length(64).regex(/^[0-9a-f]{64}$/);
export const withdrawalIntent=z.strictObject({
  schoolId:withdrawalId,studentId:withdrawalId,scope:z.enum(['SCHOOL','PLACEMENT']),yearId:withdrawalId.nullable(),
  classId:withdrawalId.nullable(),intentId:withdrawalId,revision:withdrawalRevision,reviewedOn:withdrawalDay,
  reviewedTimezone:zone,effectiveOn:withdrawalDay,effectiveOnset:instant,
}).refine(value=>withdrawalScope.safeParse(scopeOf(value)).success&&value.effectiveOn>value.reviewedOn);
export type WithdrawalIntent=z.infer<typeof withdrawalIntent>;
export const withdrawalReview=z.strictObject({intent:withdrawalIntent,fingerprint:withdrawalProof});
export const withdrawalReceipt=z.strictObject({intent:withdrawalIntent,approvalId:withdrawalId,approvedAt:instant})
  .refine(value=>Date.parse(value.approvedAt)<Date.parse(value.intent.effectiveOnset));
export type WithdrawalReceipt=z.infer<typeof withdrawalReceipt>;
export function scopeOf(value:{schoolId:string;studentId:string;scope:'SCHOOL'|'PLACEMENT';yearId:string|null;classId:string|null}){
  return {schoolId:value.schoolId,studentId:value.studentId,scope:value.scope,yearId:value.yearId,classId:value.classId};
}
export function sameWithdrawalScope(scope:WithdrawalScope,value:WithdrawalIntent){
  return scope.schoolId===value.schoolId&&scope.studentId===value.studentId&&scope.scope===value.scope&&
    scope.yearId===value.yearId&&scope.classId===value.classId;
}
export function sameWithdrawalIntent(a:WithdrawalIntent,b:WithdrawalIntent){
  return sameWithdrawalScope(withdrawalScope.parse(scopeOf(a)),b)&&a.intentId===b.intentId&&a.revision===b.revision&&
    a.reviewedOn===b.reviewedOn&&a.reviewedTimezone===b.reviewedTimezone&&a.effectiveOn===b.effectiveOn&&a.effectiveOnset===b.effectiveOnset;
}
export function sameWithdrawalReceipt(a:WithdrawalReceipt,b:WithdrawalReceipt){
  return sameWithdrawalIntent(a.intent,b.intent)&&a.approvalId===b.approvalId&&a.approvedAt===b.approvedAt;
}
export const withdrawalMode=z.enum(['author','reviewer']);
export type WithdrawalMode=z.infer<typeof withdrawalMode>;
export function hasWithdrawalGrant(permissions:readonly string[],mode:WithdrawalMode){
  return ['academics.manage','students.read','enrollment_withdrawal.'+(mode==='author'?'draft':'approve')].every(p=>permissions.includes(p));
}
export function withdrawalApiPath(input:WithdrawalScope){
  const scope=withdrawalScope.parse(input);
  return '/api/v1/schools/'+scope.schoolId+(scope.scope==='SCHOOL'?'':'/academic-years/'+scope.yearId+'/classes/'+scope.classId)+
    '/students/'+scope.studentId+'/withdrawal-intents';
}
export function withdrawalPath(scope:WithdrawalScope,selection?:string){
  const exact=withdrawalScope.parse(scope);
  return '/workspace/'+exact.schoolId+'/students/'+exact.studentId+'/withdrawal'+
    (selection?'?'+new URLSearchParams({selection}):'');
}
export function wholeSchoolWithdrawal(schoolId:string,studentId:string):WithdrawalScope{
  return withdrawalScope.parse({schoolId,studentId,scope:'SCHOOL',yearId:null,classId:null});
}
export const withdrawalChange=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.literal('draft'),effectiveOn:withdrawalDay}),
  z.strictObject({kind:z.literal('revision'),prior:withdrawalIntent,effectiveOn:withdrawalDay}),
  z.strictObject({kind:z.literal('approval'),review:withdrawalReview}),
]);
export type WithdrawalChange=z.infer<typeof withdrawalChange>;
export function changeScopeMatches(scope:WithdrawalScope,change:WithdrawalChange){
  return change.kind==='draft'||sameWithdrawalScope(scope,change.kind==='revision'?change.prior:change.review.intent);
}
export function withdrawalModeOf(change:WithdrawalChange):WithdrawalMode{
  return change.kind==='approval'?'reviewer':'author';
}
export function exactWithdrawalRecovery(scope:WithdrawalScope,change:WithdrawalChange,raw:unknown){
  if(!changeScopeMatches(scope,change))return null;
  if(change.kind==='approval'){
    const receipt=withdrawalReceipt.safeParse(raw);
    return receipt.success&&sameWithdrawalIntent(change.review.intent,receipt.data.intent)?receipt.data:null;
  }
  const intent=withdrawalIntent.safeParse(raw);
  if(!intent.success||!sameWithdrawalScope(scope,intent.data)||intent.data.effectiveOn!==change.effectiveOn)return null;
  if(change.kind==='draft')return intent.data.revision===1?intent.data:null;
  return intent.data.intentId===change.prior.intentId&&intent.data.revision===change.prior.revision+1?intent.data:null;
}
