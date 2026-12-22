'use server';
import {z} from 'zod';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {scopeSchema,modeSchema,actionSchema,knownPublication,same,eventId,knownFromReview,verifyReceipt,type Scope,type Mode,type Selection,type Outcome} from '../../../../../../lib/custom-page-private-contracts';
import {parseDraftDocument,boundedDraftBody} from '../../../../../../lib/custom-page-private-wire';
import {privatePageActor,currentPageMember,readDraft,saveDraft,readReview,readHistoricalReceipt,changePublication} from '../../../../../../lib/custom-page-private-api';
import {sealPrivatePageTicket,openPrivatePageTicket} from '../../../../../../lib/custom-page-private-ticket';
import {runDraft,runPublication} from '../../../../../../lib/custom-page-private-run';
const prepareDraft=z.strictObject({scope:scopeSchema,expectedRevision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1),raw:z.string().min(1).max(24*1024)});
const preparePublication=z.strictObject({scope:scopeSchema,action:actionSchema});
const request=z.strictObject({scope:scopeSchema,mode:modeSchema,ticket:z.string().min(1).max(65_536)});
type Prepared={kind:'ready';selection:Selection;ticket:string}|{kind:'unavailable'};
async function authorized(token:string,scope:Scope,mode:Mode){return !!await currentPageMember(token,scope,mode);}
async function session(scope:Scope,mode:Mode){
  if((await headers()).get('origin')!==appOrigin())return null;
  const token=await sessionToken();if(!token||!await authorized(token,scope,mode))return null;
  const actor=privatePageActor(token);return actor?{token,actor}:null;
}
export async function preparePageDraft(raw:unknown):Promise<Prepared>{
  try{
    const p=prepareDraft.parse(raw),document=parseDraftDocument(p.raw),s=await session(p.scope,'draft');
    if(!s)return {kind:'unavailable'};
    boundedDraftBody(p.expectedRevision,document);
    const before=await readDraft(s.token,p.scope);
    if(before.revision!==p.expectedRevision||same(before.document,document)||!await authorized(s.token,p.scope,'draft'))return {kind:'unavailable'};
    const selection:Selection={mode:'draft',review:{scope:p.scope,expectedRevision:p.expectedRevision,document}};
    return {kind:'ready',selection,ticket:await sealPrivatePageTicket(key(),s.token,selection)};
  }catch{return {kind:'unavailable'};}
}
export async function preparePagePublication(raw:unknown):Promise<Prepared>{
  try{
    const p=preparePublication.parse(raw),s=await session(p.scope,'review');if(!s)return {kind:'unavailable'};
    const review=await readReview(s.token,p.scope,s.actor,p.action);
    if(!await authorized(s.token,p.scope,'review'))return {kind:'unavailable'};
    const selection:Selection={mode:'review',scope:p.scope,review};
    return {kind:'ready',selection,ticket:await sealPrivatePageTicket(key(),s.token,selection)};
  }catch{return {kind:'unavailable'};}
}
export async function confirmPageSelection(raw:unknown):Promise<Outcome>{
  try{
    const p=request.extend({confirmed:z.literal(true)}).parse(raw),s=await session(p.scope,p.mode);if(!s)return {kind:'unavailable'};
    const selected=await openPrivatePageTicket(key(),s.token,p.scope,p.mode,p.ticket);if(!selected)return {kind:'stale'};
    if(selected.mode==='draft')return runDraft(selected.review,()=>readDraft(s.token,p.scope),()=>saveDraft(s.token,selected.review),()=>authorized(s.token,p.scope,'draft'));
    const known=knownFromReview(selected.scope,selected.review);
    return runPublication(selected.scope,selected.review,s.actor,()=>readReview(s.token,p.scope,s.actor,selected.review.action),
      ()=>readHistoricalReceipt(s.token,known,s.actor),()=>changePublication(s.token,known),()=>authorized(s.token,p.scope,'review'));
  }catch{return {kind:'unknown'};}
}
export async function checkKnownPagePublication(raw:unknown):Promise<Outcome>{
  try{
    const p=knownPublication.parse(raw),s=await session(p.scope,'review');if(!s)return {kind:'unavailable'};
    if(p.eventId!==eventId(s.actor,p.scope,p.action,p.expectedPublicationRevision,p.expectedDraftRevision))return {kind:'unavailable'};
    const result=await readHistoricalReceipt(s.token,p,s.actor);
    return result&&await authorized(s.token,p.scope,'review')?{kind:'recorded',receipt:verifyReceipt(result,p,s.actor)}:{kind:'unknown'};
  }catch{return {kind:'unknown'};}
}
