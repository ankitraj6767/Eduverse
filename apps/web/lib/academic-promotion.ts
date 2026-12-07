import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {response} from './api';
import {exactYearPlacement} from './academic-placement-api';
import {academicClassSchema,academicYearSchema,ACADEMICS_READ} from './contracts';
import {studentRecordSchema} from './student-record-contracts';
import {getPlacementProvenance} from './placement-provenance-api';
import {canReadPlacementProvenance,placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts';

const id=z.uuid(), selection=z.string().min(30).max(1800), recorded=z.iso.datetime({offset:true});
export const promotionQuery=z.strictObject({selection,targetYear:id.optional(),targetClass:id.optional(),recorded:selection.optional()})
  .refine(value=>value.recorded?!value.targetYear&&!value.targetClass:!value.targetClass||!!value.targetYear);
const target=z.strictObject({targetYearId:id,targetClassId:id});
const academicYears=z.array(academicYearSchema).max(200).refine(rows=>distinct(rows.map(row=>row.id))&&
  rows.every(row=>row.startsOn<=row.endsOn));
const academicClasses=z.array(academicClassSchema).max(400).refine(rows=>distinct(rows.map(row=>row.id)));
const review=z.strictObject({
  source:placementProvenanceScope,placedAt:recorded,sourceYear:academicYearSchema,sourceClass:academicClassSchema,
  year:academicYearSchema,cls:academicClassSchema,learner:studentRecordSchema,targetAlreadyPlaced:z.boolean(),
});
type ReviewedPromotion=z.output<typeof review>;
const hash=z.string().regex(/^[a-f0-9]{64}$/);
const sealedScope=target.extend({source:placementProvenanceScope,basis:hash});
const claims=z.object({actor:hash,review:sealedScope});
const audience='eduverse-reviewed-academic-promotion-v1', issuer='eduverse-web', ttl='5m';
const recordedAudience='eduverse-recorded-academic-promotion-read-v1';
const recordedClaims=target.extend({actor:hash,school:id,sourceTicket:hash}).strict();
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
export const promotionFingerprint=(value:ReviewedPromotion)=>binding(JSON.stringify(review.parse(value)));

function distinct(values:readonly string[]){return new Set(values).size===values.length;}
export function canReviewPromotion(grants:readonly string[]){
  return grants.includes(ACADEMICS_READ)&&canReadPlacementProvenance(grants);
}
export function promotionPath(school:string,source:string,targetYear?:string,targetClass?:string){
  return '/workspace/'+id.parse(school)+'/academics/promotion?'+new URLSearchParams({
    selection:selection.parse(source),...(targetYear?{targetYear:id.parse(targetYear)}:{}),
    ...(targetYear&&targetClass?{targetClass:id.parse(targetClass)}:{}),
  });
}
export function recordedPromotionCheckPath(school:string,source:string,recorded:string){
  return '/workspace/'+id.parse(school)+'/academics/promotion?'+new URLSearchParams({
    selection:selection.parse(source),recorded:selection.parse(recorded),
  });
}
export class IncompletePromotionBasis extends Error {}

async function completeJson(path:string,token:string,body?:z.output<typeof target>){
  const reply=await response(path,token,body,body?'PUT':'GET');
  // Only the write receipt commits the UI to a recorded outcome.
  // A gateway or alternate representation is not that acknowledgement.
  const invalidReceiptMedia=body&&reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json';
  if(reply.status!==200||reply.headers.has('Content-Range')||invalidReceiptMedia){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompletePromotionBasis('Incomplete promotion response');
  }
  try{return await reply.json();}
  catch(error){if(error instanceof SyntaxError)throw new IncompletePromotionBasis('Invalid promotion response');throw error;}
}
export async function reviewPromotion(token:string,source:PlacementProvenanceScope,targetYear?:string,targetClass?:string){
  const {school,year,cls,student}=placementProvenanceScope.parse(source);
  const provenance=await getPlacementProvenance(token,source);
  if(provenance.outgoingPromotionRecordedAt)return {kind:'recorded' as const};
  const base='/api/v1/schools/'+school+'/academic-years';
  const years=academicYears.parse(await completeJson(base,token));
  // The native list is limited to 200 most recent rows. A capped response cannot prove the next year.
  if(years.length===200)throw new IncompletePromotionBasis('Academic year catalogue may be incomplete');
  const sourceYear=years.find(row=>row.id===year);
  if(!sourceYear||sourceYear.startsOn!==provenance.academicYearStartsOn||sourceYear.endsOn!==provenance.academicYearEndsOn)
    throw new IncompletePromotionBasis('Source year could not be verified');
  const following=years.filter(row=>row.startsOn>sourceYear.endsOn);
  const first=following.reduce<string|null>((earliest,row)=>!earliest||row.startsOn<earliest?row.startsOn:earliest,null);
  const options=following.filter(row=>row.startsOn===first);
  const chosen=options.find(row=>row.id===targetYear);
  if(targetYear&&!chosen)return {kind:'invalid' as const};
  const inYear=async (yearId:string)=>{
    const values=academicClasses.parse(await completeJson(base+'/'+yearId+'/classes',token));
    if(values.some(row=>row.yearId!==yearId))throw new IncompletePromotionBasis('Wrong academic year for classes');
    return values;
  };
  const sourceClass=(await inYear(year)).find(row=>row.id===cls);
  if(!sourceClass)throw new IncompletePromotionBasis('Source class could not be verified');
  const learner=studentRecordSchema.parse(await completeJson('/api/v1/schools/'+school+'/students/'+student,token));
  if(learner.id!==source.student)throw new IncompletePromotionBasis('Student selection could not be verified');
  const basis={sourceYear,sourceClass,learner,options};
  if(!chosen)return {kind:'years' as const,...basis};
  const classes=await inYear(chosen.id);
  if(!targetClass)return {kind:'classes' as const,...basis,year:chosen,classes};
  const destination=classes.find(row=>row.id===targetClass);
  if(!destination)return {kind:'invalid' as const};
  const existing=await exactYearPlacement(token,school,student,chosen.id);
  if(existing.kind==='unverified')throw new IncompletePromotionBasis('Target placement could not be verified');
  if(existing.kind==='placed'&&existing.placement.classId!==destination.id)return {kind:'conflict' as const};
  return {kind:'review' as const,basis:review.parse({source,placedAt:provenance.placementRecordedAt,sourceYear,sourceClass,
    year:chosen,cls:destination,learner,targetAlreadyPlaced:existing.kind==='placed'})};
}
export async function sealReviewedPromotion(key:Uint8Array,token:string,basis:ReviewedPromotion){
  const value=sealedScope.parse({source:basis.source,targetYearId:basis.year.id,targetClassId:basis.cls.id,basis:promotionFingerprint(basis)});
  return new EncryptJWT(claims.parse({actor:binding(token),review:value})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openReviewedPromotion(key:Uint8Array,token:string,school:string,value:unknown){
  if(typeof value!=='string'||value.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const saved=claims.parse(payload);
    return saved.actor===binding(token)&&saved.review.source.school===school?saved.review:null;
  }catch{return null;}
}
// This locator cannot be opened by the write path. The source selection already
// carries its school/class/learner references; bind its exact bytes instead of repeating them.
export async function sealRecordedPromotionCheck(key:Uint8Array,token:string,original:string,basis:ReviewedPromotion){
  const {source,year,cls}=review.parse(basis);
  const data=recordedClaims.parse({actor:binding(token),school:source.school,sourceTicket:binding(selection.parse(original)),
    targetYearId:year.id,targetClassId:cls.id});
  return new EncryptJWT(data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(recordedAudience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openRecordedPromotionCheck(key:Uint8Array,token:string,school:string,original:string,value:unknown){
  const selected=selection.safeParse(value);
  if(!selected.success)return null;
  try{
    const {payload}=await jwtDecrypt(selected.data,key,{issuer,audience:recordedAudience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    // Verify JWT standard claims via jose, then project only the application claims.
    const saved=recordedClaims.parse({actor:payload.actor,school:payload.school,sourceTicket:payload.sourceTicket,
      targetYearId:payload.targetYearId,targetClassId:payload.targetClassId});
    return saved.actor===binding(token)&&saved.school===school&&saved.sourceTicket===binding(selection.parse(original))
      ?{targetYearId:saved.targetYearId,targetClassId:saved.targetClassId}:null;
  }catch{return null;}
}

const receipt=z.strictObject({studentId:id,sourceYearId:id,targetYearId:id,targetClassId:id,promotedAt:recorded});
export async function recordReviewedPromotion(token:string,verified:ReviewedPromotion){
  const {source,year,cls}=verified;
  const body=target.parse({targetYearId:year.id,targetClassId:cls.id});
  const exact='/api/v1/schools/'+source.school+'/academic-years/'+source.year+'/students/'+source.student+'/promotion';
  const result=receipt.parse(await completeJson(exact,token,body));
  if(result.studentId!==source.student||result.sourceYearId!==source.year||
    result.targetYearId!==body.targetYearId||result.targetClassId!==body.targetClassId)
    throw new IncompletePromotionBasis('Unexpected promotion acknowledgment');
  return result;
}
