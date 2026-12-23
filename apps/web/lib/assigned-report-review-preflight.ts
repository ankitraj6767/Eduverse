import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships} from './api';
import {sessionToken} from './auth';

export const APPROVAL_RECORDED_INTENT='APPROVE', RELEASE_RECORDED_INTENT='RELEASE';
export const RELEASE_ASSIGNED_REPORT='reports.cards.publish';
const approve='reports.cards.approve',issuer='eduverse-web',audience='eduverse-assigned-report-recorded-intent-v1',ttl=480;
const id=z.uuid().refine(v=>v.length===36&&v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const intent=z.enum(['APPROVE','RELEASE']);
const scope=z.strictObject({schoolId:id,yearId:id,termId:id,classId:id,studentId:id,cardId:id,
 currentDraftVersion:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),
 reviewRevision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1)});
const selection=scope.extend({intent});
export type AssignedReviewPreflightSelection=z.output<typeof selection>;
export type AssignedReviewPreflightIntent=z.output<typeof intent>;
const digest=(v:string)=>createHash('sha256').update(v).digest('hex');
const time=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:time,exp:time,
 binding:z.string().length(64).regex(/^[0-9a-f]{64}$/),selection});
const wire=z.string().max(1800).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
export const assignedReviewPreflightQuery=z.strictObject({selected:wire});
export function mayCheckAssignedReviewIntent(permissions:readonly string[],kind:AssignedReviewPreflightIntent){
 return permissions.includes(approve)&&(kind==='APPROVE'||permissions.includes(RELEASE_ASSIGNED_REPORT));
}
export async function sealAssignedReviewPreflight(key:Uint8Array,token:string,exact:unknown,kind:AssignedReviewPreflightIntent){
 const parsed=scope.parse(exact),now=Math.floor(Date.now()/1000);
 return wire.parse(await new EncryptJWT({binding:digest(token),selection:selection.parse({...parsed,intent:kind})})
  .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export async function openAssignedReviewPreflight(key:Uint8Array,token:string,school:string,raw:unknown){
 const value=wire.safeParse(raw);if(!value.success||!id.safeParse(school).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(value.data,key,{issuer,audience,keyManagementAlgorithms:['dir'],
   contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM')return null;
  const p=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(!p.success||p.data.iat>now||p.data.exp<=now||p.data.exp<=p.data.iat||p.data.exp-p.data.iat>ttl||
    p.data.binding!==digest(token)||p.data.selection.schoolId!==school)return null;
  return p.data.selection;
 }catch{return null;}
}
export const assignedReviewPreflightHref=(school:string,ticket:string)=>'/workspace/'+id.parse(school)+'/assigned-report-drafts/preflight?'+
 new URLSearchParams({selected:wire.parse(ticket)});
const endpoint=(x:AssignedReviewPreflightSelection)=>'/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId+
 '/terms/'+x.termId+'/classes/'+x.classId+'/students/'+x.studentId+'/report-review-status/preflight';

const result=selection.extend({observedState:z.enum(['MATCHES_RECORDED_STATE','DOES_NOT_MATCH_RECORDED_STATE'])});
export type AssignedReviewRecordedState=z.output<typeof result>['observedState'];
const maxBytes=8192;
const directives=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','deflate','br']);
function decode(raw:string):unknown{
 const keys=new Set<string>(),property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'){if(++depth!==1)throw Error('Invalid review intent');continue;}
  if(token[0]==='}'){if(--depth!==0)throw Error('Invalid review intent');continue;}
  if(token[0]==='['||token[0]===']')throw Error('Invalid review intent');
  if(token[0][0]!=='"'){
   if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw Error('Invalid review intent');
   continue;
  }
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){const name:string=JSON.parse(token[0]);if(depth!==1||keys.has(name))throw Error('Invalid review intent');keys.add(name);}
 }
 return JSON.parse(raw);
}
async function readWire(reply:Response,expected:AssignedReviewPreflightSelection){
 const headers=reply.headers,policy=(headers.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
  length=headers.get('content-length'),age=headers.get('age'),encoding=headers.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==200||reply.redirected||headers.has('content-range')||!policy.includes('no-store')||
   new Set(policy).size!==policy.length||!policy.every(v=>directives.has(v))||(age!==null&&age!=='0')||
   (encoding!==undefined&&!encodings.has(encoding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,3})$/.test(length)||Number(length)>maxBytes))||
   !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(headers.get('content-type')??'')){
  void reply.body?.cancel().catch(()=>{});return null;
 }
 const reader=reply.body?.getReader();if(!reader)return null;
 try{
  let raw='',bytes=0;const utf8=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const piece=await reader.read();if(piece.done)break;bytes+=piece.value.byteLength;if(bytes>maxBytes)return null;raw+=utf8.decode(piece.value,{stream:true});}
  if((!encoding||encoding==='identity')&&length!==null&&bytes!==Number(length))return null;
  const parsed=result.safeParse(decode(raw+utf8.decode()));if(!parsed.success)return null;
  for(const field of Object.keys(expected) as (keyof AssignedReviewPreflightSelection)[])if(parsed.data[field]!==expected[field])return null;
  return parsed.data.observedState;
 }catch{return null;}finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
// This additional strict membership proof applies only to the new intent
// check and its link, not the existing assigned-draft preview/navigation.
export async function currentAssignedReviewPreflightSchool(token:string,school:string,kind:AssignedReviewPreflightIntent){
 if(!id.safeParse(school).success||await sessionToken()!==token)return null;
 const rows=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||rows.some(row=>!id.safeParse(row.id).success)||
   new Set(rows.map(row=>row.id)).size!==rows.length)return null;
 const exact=rows.find(row=>row.id===school);
 return exact&&mayCheckAssignedReviewIntent(exact.permissions,kind)?exact:null;
}
export async function observeAssignedReviewPreflight(token:string,raw:AssignedReviewPreflightSelection){
 const x=selection.parse(raw);
 const before=await currentAssignedReviewPreflightSchool(token,x.schoolId,x.intent);if(!before||await sessionToken()!==token)throw new ApiError(403);
 let observed:AssignedReviewRecordedState|null=null;
 try{
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw Error('Invalid API origin');
  const reply=await fetch(new URL(endpoint(x),base.origin),{method:'GET',redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000),
   headers:{Accept:'application/json',Authorization:'Bearer '+token,
    'X-Eduverse-Report-Review-Intent':x.intent,'X-Eduverse-Report-Card':x.cardId,
    'X-Eduverse-Report-Version':String(x.currentDraftVersion),'X-Eduverse-Review-Revision':String(x.reviewRevision)}});
  if([401,403,404].includes(reply.status)){
   void reply.body?.cancel().catch(()=>{});throw new ApiError(reply.status);
  }
  observed=await readWire(reply,x);
 }catch(error){if(error instanceof ApiError)throw error;}
 const after=await currentAssignedReviewPreflightSchool(token,x.schoolId,x.intent);
 if(!after||await sessionToken()!==token)throw new ApiError(403);
 return {school:after,observed};
}
