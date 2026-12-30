import {createHmac} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';
import {recognitionKind} from './staff-recognition-contracts.ts';
import {readPipelineCopyPrivateWire} from './reviewed-pipeline-copy-wire.ts';

const uuid=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
const operation=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
const recordId=z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
const fingerprint=z.string().regex(/^[0-9a-f]{64}$/);
const line=(max:number)=>z.string().max(max).refine(s=>!/[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(s));
const title=line(100).refine(s=>s.trim()===s&&s.trim().length>0);
const labels={academicYearLabel:line(100).min(1),classLabel:line(100).min(1),section:line(80)};
export const reviewedScope=z.strictObject({schoolId:uuid,studentId:uuid});
export const reviewedPlacement=z.strictObject({academicYearId:uuid,...labels});
export const reviewedContext=z.strictObject({placements:z.array(reviewedPlacement).max(20).refine(a=>new Set(a.map(p=>p.academicYearId)).size===a.length)});
export const reviewedCaps=z.strictObject({canRead:z.boolean(),canDraft:z.boolean(),canReview:z.boolean(),canPublish:z.boolean(),schoolToday:calendarDay,titleGuidance:line(300).min(1)});
export const reviewedInput=z.strictObject({academicYearId:uuid,kind:recognitionKind,title});
export const reviewedBasis=z.strictObject({scope:reviewedScope,input:reviewedInput,placement:reviewedPlacement,day:calendarDay,operationId:operation,expectedFingerprint:fingerprint,canRead:z.boolean()});
export const reviewWire=z.strictObject({...labels,schoolDay:calendarDay,kind:recognitionKind,title,operationId:operation,expectedFingerprint:fingerprint});
export const receiptWire=z.strictObject({id:recordId,state:z.literal('DRAFT'),revision:z.literal(0),operationId:operation,intentFingerprint:fingerprint});
export const pointWire=z.strictObject({id:recordId,state:z.literal('DRAFT'),revision:z.literal(0),kind:recognitionKind,title,...labels,recordedOn:calendarDay,releasedOn:z.null()});
export type ReviewedBasis=z.infer<typeof reviewedBasis>;
export type ReviewedScope=z.infer<typeof reviewedScope>;
export type ReviewedPlacement=z.infer<typeof reviewedPlacement>;
export type ReviewedInput=z.infer<typeof reviewedInput>;
export type ReviewWire=z.infer<typeof reviewWire>;
export function samePlacement(a:ReviewedPlacement,b:ReviewedPlacement){
  return a.academicYearId===b.academicYearId&&a.academicYearLabel===b.academicYearLabel&&a.classLabel===b.classLabel&&a.section===b.section;
}
export function matchesReview(input:ReviewedInput,p:ReviewedPlacement,day:string,review:ReviewWire){
  return input.academicYearId===p.academicYearId&&review.academicYearLabel===p.academicYearLabel&&review.classLabel===p.classLabel&&review.section===p.section&&
    review.schoolDay===day&&review.kind===input.kind&&review.title===input.title;
}
export function matchesPoint(b:ReviewedBasis,id:string,p:z.infer<typeof pointWire>){
  return p.id===id&&p.kind===b.input.kind&&p.title===b.input.title&&p.academicYearLabel===b.placement.academicYearLabel&&
    p.classLabel===b.placement.classLabel&&p.section===b.placement.section&&p.recordedOn===b.day;
}
const issuer='eduverse-web',audience='eduverse-reviewed-recognition-draft-v1';
const proof=(key:Uint8Array,token:string)=>createHmac('sha256',key).update(audience+'\0').update(token).digest('hex');
const ticket=z.strictObject({basis:reviewedBasis,bearer:fingerprint});
export async function sealRecognition(key:Uint8Array,token:string,basis:ReviewedBasis){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(ticket.parse({basis,bearer:proof(key,token)})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+300).encrypt(key);
}
export async function openRecognition(key:Uint8Array,token:string,scope:ReviewedScope,selection:unknown):Promise<ReviewedBasis|null>{
  if(typeof selection!=='string'||selection.length>16_384)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,maxTokenAge:'5m',keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp']});
    if(Object.keys(payload).sort().join(',')!=='aud,basis,bearer,exp,iat,iss'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||payload.exp<=payload.iat||payload.exp-payload.iat>300)return null;
    const p=ticket.parse({basis:payload.basis,bearer:payload.bearer});
    return p.bearer===proof(key,token)&&p.basis.scope.schoolId===scope.schoolId&&p.basis.scope.studentId===scope.studentId?p.basis:null;
  }catch{return null;}
}
type Claim={id:string;owner:symbol};
type Fence={pending:boolean;until:number;owner:symbol};
const registry=globalThis as typeof globalThis&{eduverseReviewedRecognitionFenceV1?:Map<string,Fence>};
const fences=registry.eduverseReviewedRecognitionFenceV1??=new Map<string,Fence>();
export function claimRecognition(key:Uint8Array,token:string,basis:ReviewedBasis):Claim|null{
  const now=Date.now();for(const [k,v] of fences)if(!v.pending&&v.until<=now)fences.delete(k);
  const id=createHmac('sha256',key).update(audience+'\0').update(JSON.stringify([token,basis.scope,basis.operationId])).digest('hex');
  if(fences.has(id)||fences.size>=8192)return null;
  const owner=Symbol();fences.set(id,{pending:true,until:0,owner});return {id,owner};
}
export function finishRecognition(c:Claim){const v=fences.get(c.id);if(v?.owner===c.owner){v.pending=false;v.until=Date.now()+20*60_000;}}
type Deps={fresh:()=>Promise<boolean>;claim:()=>Claim|null;finish:(c:Claim)=>void;post:()=>Promise<Response>;point:(id:string)=>Promise<Response>};
export async function runRecognition(b:ReviewedBasis,d:Deps):Promise<'not-sent'|'uncertain'|'recorded'|'observed'>{
  let claim:Claim|null=null;
  try{
    if(!await d.fresh())return 'not-sent';
    claim=d.claim();if(!claim)return 'not-sent';
    const receipt=receiptWire.parse(await readPipelineCopyPrivateWire(await d.post(),[201],true));
    if(receipt.operationId!==b.operationId||receipt.intentFingerprint!==b.expectedFingerprint||!await d.fresh())return 'uncertain';
    if(!b.canRead)return 'recorded';
    const point=pointWire.parse(await readPipelineCopyPrivateWire(await d.point(receipt.id),[200],true));
    if(!matchesPoint(b,receipt.id,point)||!await d.fresh())return 'uncertain';
    return 'observed';
  }catch{return claim?'uncertain':'not-sent';}
  finally{if(claim)d.finish(claim);}
}
