import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {currentExamMark,qualifiedMarkRoster,markSessions} from './exam-mark-api';
import {examMarksUrl,markRosterModeSchema,MARK_PAGE,MARKS_APPROVE,MARKS_PUBLISH,type MarkSession,type StaffMark} from './exam-mark-contracts';

const id=z.uuid(), revision=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const selection=z.string().min(30).max(1800), digest=z.string().regex(/^[a-f0-9]{64}$/);
const actions=z.enum(['APPROVE','RELEASE']);
type CheckedAction=z.output<typeof actions>;
const scope=z.strictObject({school:id,exam:id,student:id,sessionAfter:id.optional(),after:id.optional(),rosterMode:markRosterModeSchema.optional()});
type Scope=z.output<typeof scope>;
const check=z.strictObject({scope,action:actions,revision,version:revision,mark:digest});
type Check=z.output<typeof check>;
const claims=z.object({actor:digest,check});
const audience='eduverse-exam-mark-decision-check-v1',issuer='eduverse-web',ttl='8m';
const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
const fingerprint=(value:StaffMark)=>hash(JSON.stringify([value.version,value.status,value.points,value.maximumPoints]));
export const markDecisionCheckQuery=z.strictObject({selection});
export const markDecisionGrant=(action:CheckedAction)=>action==='APPROVE'?MARKS_APPROVE:MARKS_PUBLISH;
export type MarkDecisionLinks=Partial<Record<CheckedAction,string>>;

export function markDecisionPath(school:string,ticket:string){
  return '/workspace/'+id.parse(school)+'/exam-marks/decision-check?'+new URLSearchParams({selection:selection.parse(ticket)});
}
export async function markDecisionLinks(secret:Uint8Array,token:string,rawScope:Scope,grants:string[],session:MarkSession,value:StaffMark){
  const checkedScope=scope.parse(rawScope), result:MarkDecisionLinks={};
  if(checkedScope.rosterMode==='first'||checkedScope.exam!==session.id||session.maximumPoints!==value.maximumPoints||
    value.revision===Number.MAX_SAFE_INTEGER||value.version===Number.MAX_SAFE_INTEGER)return result;
  for(const action of actions.options){
    if(!grants.includes(markDecisionGrant(action)))continue;
    const allowed=action==='APPROVE'?session.state!=='CANCELLED'&&value.approvedVersion===null:
      session.state==='PUBLISHED'&&value.approvedVersion===value.version&&value.releasedVersion!==value.version;
    if(!allowed)continue;
    const ticket=await new EncryptJWT(claims.parse({actor:hash(token),
      check:{scope:checkedScope,action,revision:value.revision,version:value.version,mark:fingerprint(value)}}))
      .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt()
      .setExpirationTime(ttl).encrypt(secret);
    result[action]=markDecisionPath(checkedScope.school,ticket);
  }
  return result;
}
export async function openMarkDecisionCheck(secret:Uint8Array,token:string,school:string,ticket:string){
  if(!selection.safeParse(ticket).success)return null;
  try {
    const {payload}=await jwtDecrypt(ticket,secret,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const envelope=claims.parse(payload);
    return envelope.actor===hash(token)&&envelope.check.scope.school===school?envelope.check:null;
  } catch {return null;}
}
export function markDecisionReturn(value:Check){
  const {school,exam,student,after,sessionAfter,rosterMode}=value.scope;
  return examMarksUrl(school,{exam,student,after,sessionAfter,rosterMode});
}
export async function readMarkDecision(token:string,value:Check){
  const {school,exam,student,after,sessionAfter,rosterMode}=value.scope;
  if(rosterMode==='first')return {kind:'out-of-scope' as const};
  const currentExam=(await markSessions(token,school,sessionAfter)).slice(0,MARK_PAGE).find(row=>row.id===exam);
  if(!currentExam||currentExam.maximumPoints===null)return {kind:'out-of-scope' as const};
  const listed=(await qualifiedMarkRoster(token,school,exam,after,rosterMode)).slice(0,MARK_PAGE).some(row=>row.studentId===student);
  if(!listed)return {kind:'out-of-scope' as const};
  const current=await currentExamMark(token,school,exam,student);
  // Exact SHA binds only the reviewed version/status/points/immutable maximum.
  // Current observations never attribute an earlier transition to one actor.
  if(!current)return {kind:'out-of-scope' as const};
  if(rosterMode==='recorded'&&!(await qualifiedMarkRoster(token,school,exam,after,rosterMode)).slice(0,MARK_PAGE).some(row=>row.studentId===student))
    return {kind:'out-of-scope' as const};
  if(current.maximumPoints!==currentExam.maximumPoints)return {kind:'unknown' as const};
  if(current.version>value.version)return {kind:'superseded' as const};
  if(current.revision<=value.revision||current.version!==value.version||fingerprint(current)!==value.mark||
    current.approvedVersion!==value.version)return {kind:'unknown' as const};
  return value.action==='APPROVE'||(currentExam.state==='PUBLISHED'&&current.releasedVersion===value.version)
    ? {kind:'recorded' as const}
    : {kind:'unknown' as const};
}
