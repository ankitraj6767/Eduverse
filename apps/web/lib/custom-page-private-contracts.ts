import {z} from 'zod';
import {createHash} from 'node:crypto';
import {customPublicPageDocument} from './custom-public-page-contracts.ts';
const id=z.string().length(36).regex(/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
const reserved=new Set(['home','homepage','academic-programs','programs','admissions','admission-forms','apply','application','sign-in','login','workspace','admin','api','sitemap','robots','assets','files','media']);
export const pageKey=z.string().max(40).regex(/^[a-z][a-z0-9-]{0,39}$/).refine(v=>!/[^a-z0-9-]/.test(v)&&!v.endsWith('-')&&!v.includes('--')&&!reserved.has(v));
export const scopeSchema=z.strictObject({school:id,page:pageKey});
export const modeSchema=z.enum(['draft','review']);
export const actionSchema=z.enum(['PUBLISH','WITHDRAW']);
const max=Number.MAX_SAFE_INTEGER,revision=z.number().int().min(0).max(max),expected=revision.max(max-1),positive=revision.min(1);
const document=customPublicPageDocument;
export const knownPublication=z.strictObject({scope:scopeSchema,action:actionSchema,expectedPublicationRevision:expected,expectedDraftRevision:positive,eventId:id});
export const publicationReview=z.strictObject({schoolId:id,pageKey,action:actionSchema,expectedPublicationRevision:expected,expectedDraftRevision:positive,document:document.nullable(),eventId:id});
export const draftView=z.strictObject({schoolId:id,pageKey,revision,document:document.nullable()});
export const publicationView=z.strictObject({schoolId:id,pageKey,publicationRevision:revision,publishedDraftRevision:positive.nullable(),publishedDocument:document.nullable(),draftRevision:positive.nullable(),draftDocument:document.nullable(),canPublish:z.boolean(),canWithdraw:z.boolean()});
export const publicationReceipt=z.strictObject({schoolId:id,pageKey,recordedPublicationRevision:positive,recordedDraftRevision:positive,recordedAction:actionSchema,eventId:id});
export const draftReview=z.strictObject({scope:scopeSchema,expectedRevision:expected,document});
export const selectionSchema=z.discriminatedUnion('mode',[z.strictObject({mode:z.literal('draft'),review:draftReview}),z.strictObject({mode:z.literal('review'),scope:scopeSchema,review:publicationReview})]);
export type Scope=z.infer<typeof scopeSchema>;
export type Mode=z.infer<typeof modeSchema>;
export type Action=z.infer<typeof actionSchema>;
export type DraftView=z.infer<typeof draftView>;
export type PublicationView=z.infer<typeof publicationView>;
export type Receipt=z.infer<typeof publicationReceipt>;
export type Review=z.infer<typeof publicationReview>;
export type Known=z.infer<typeof knownPublication>;
export type Selection=z.infer<typeof selectionSchema>;
export type DraftReview=z.infer<typeof draftReview>;
export type Outcome={kind:'saved';draft:DraftView}|{kind:'recorded';receipt:Receipt}|{kind:'stale'|'unavailable'|'unknown'};
const invalid=()=>Error('Unverified exact custom page');
export const same=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
function scoped(value:{schoolId:string;pageKey:string},scope:Scope){
  if(value.schoolId!==scope.school||value.pageKey!==scope.page)throw invalid();
}
export function verifyDraft(raw:unknown,scope:Scope):DraftView{
  const value=draftView.parse(raw);scoped(value,scope);
  if((value.revision===0)!==(value.document===null))throw invalid();return value;
}
export function verifyPublication(raw:unknown,scope:Scope):PublicationView{
  const v=publicationView.parse(raw);scoped(v,scope);
  if(v.draftRevision===null&&v.draftDocument!==null||v.publishedDraftRevision===null&&v.publishedDocument!==null||
    v.canPublish&&(v.draftRevision===null||v.draftDocument===null)||v.canWithdraw!==(v.publishedDraftRevision!==null)||
    v.publicationRevision===0&&v.publishedDraftRevision!==null||
    v.publishedDraftRevision!==null&&(v.draftRevision===null||v.publishedDraftRevision>v.draftRevision))throw invalid();
  return v;
}
export function eventId(actor:string,scope:Scope,action:Action,pub:number,draft:number){
  const n=(v:number)=>{const b=Buffer.alloc(8);b.writeBigInt64BE(BigInt(v));return b;};
  const field=(v:string)=>{const b=Buffer.from(v,'utf8'),size=Buffer.alloc(4);size.writeInt32BE(b.length);return Buffer.concat([size,b]);};
  const d=createHash('sha256').update(Buffer.concat([...['eduverse-custom-public-page-event-v1',actor,scope.school,scope.page,action].map(field),n(pub),n(draft)])).digest();
  d[6]=(d[6]&15)|128;d[8]=(d[8]&63)|128;const h=d.subarray(0,16).toString('hex');
  return h.slice(0,8)+'-'+h.slice(8,12)+'-'+h.slice(12,16)+'-'+h.slice(16,20)+'-'+h.slice(20);
}
export function verifyReview(raw:unknown,scope:Scope,actor:string,action:Action):Review{
  const r=publicationReview.parse(raw);scoped(r,scope);
  if(r.action!==action||action==='PUBLISH'&&r.document===null||r.eventId!==eventId(actor,scope,action,r.expectedPublicationRevision,r.expectedDraftRevision))throw invalid();return r;
}
export function knownFromReview(scope:Scope,r:Review):Known{
  return {scope,action:r.action,expectedPublicationRevision:r.expectedPublicationRevision,expectedDraftRevision:r.expectedDraftRevision,eventId:r.eventId};
}
export function verifyReceipt(raw:unknown,known:Known,actor:string):Receipt{
  const r=publicationReceipt.parse(raw);scoped(r,known.scope);
  if(known.eventId!==eventId(actor,known.scope,known.action,known.expectedPublicationRevision,known.expectedDraftRevision)||
    r.eventId!==known.eventId||r.recordedAction!==known.action||r.recordedPublicationRevision!==known.expectedPublicationRevision+1||
    r.recordedDraftRevision!==known.expectedDraftRevision)throw invalid();return r;
}
export function verifySaved(raw:unknown,review:DraftReview):DraftView{
  const r=verifyDraft(raw,review.scope);
  if(r.revision!==review.expectedRevision+1||!same(r.document,review.document))throw invalid();return r;
}
export function scopeOf(selection:Selection):Scope{return selection.mode==='draft'?selection.review.scope:selection.scope;}
export function privatePath(scope:Scope){const s=scopeSchema.parse(scope);return '/api/v1/schools/'+s.school+'/website/custom-pages/'+s.page;}
