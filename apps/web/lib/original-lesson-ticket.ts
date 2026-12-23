import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {lessonPeriodChoice,lessonDatedScope,lessonClock,lessonDate,type LessonPeriodChoice,type LessonDatedScope} from './dated-lesson-plan-contracts.ts';

const issuer='eduverse-web',audience='eduverse-original-assigned-lesson-v1',ttl=540;
export const originalId=(value:unknown):value is string=>typeof value==='string'&&value.length===36&&/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(value)&&value!=='00000000-0000-0000-0000-000000000000';
export function exactOriginalPeriod(scope:LessonDatedScope|LessonPeriodChoice){
 return [scope.school,scope.year,scope.cls,scope.term,scope.period].every(originalId)&&
  ('lessonOn' in scope?scope.lessonOn.length===10&&lessonDate.safeParse(scope.lessonOn).success:scope.startsOn.length===10&&scope.endsOn.length===10);
}
const choice=z.discriminatedUnion('kind',[
 z.strictObject({kind:z.literal('period'),period:lessonPeriodChoice.refine(exactOriginalPeriod)}),
 z.strictObject({kind:z.literal('review'),scope:lessonDatedScope.refine(exactOriginalPeriod),clock:lessonClock,
  prior:z.string().refine(originalId).nullable()})
]).refine(v=>v.kind==='period'||((v.clock.expectedRevision===0)===(v.prior===null)));
export type OriginalLessonChoice=z.output<typeof choice>;
const fingerprint=z.string().length(64).regex(/^[0-9a-f]{64}$/);
const custom=z.strictObject({mode:z.literal('original-assignment-only'),fingerprint,selection:choice});
const claims=custom.extend({iss:z.literal(issuer),aud:z.literal(audience),iat:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),
 exp:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER)}).refine(v=>v.exp>v.iat&&v.exp-v.iat<=ttl);
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealOriginalLesson(key:Uint8Array,token:string,selection:OriginalLessonChoice){
 const iat=Math.floor(Date.now()/1000);
 return new EncryptJWT(custom.parse({mode:'original-assignment-only',fingerprint:hash(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(iat).setExpirationTime(iat+ttl).encrypt(key);
}
export async function openOriginalLesson(key:Uint8Array,token:string,school:string,value:string){
 if(!originalId(school)||typeof value!=='string'||value.length>3000)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
  if(Object.keys(protectedHeader).length!==2||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM')return null;
  const parsed=claims.parse(payload),selection=parsed.selection;
  return parsed.fingerprint===hash(token)&&(selection.kind==='period'?selection.period.school:selection.scope.school)===school?selection:null;
 }catch{return null;}
}
export const originalLessonQuery=z.strictObject({selection:z.string().min(30).max(3000),date:lessonDate.refine(s=>s.length===10).optional()});
export function originalLessonPath(school:string,selection:string,date?:string){
 if(!originalId(school))throw Error('Invalid school');
 return '/workspace/'+school+'/my-regular-timetable/lesson-plan?'+new URLSearchParams({selection,...(date?{date}: {})});
}
