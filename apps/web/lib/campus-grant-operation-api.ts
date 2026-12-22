import 'server-only';
import {memberships,response} from './api';
import {sessionToken} from './auth';
import {CAMPUS_GRANT_MANAGER,campusGrantId,knownCampusGrantSubject,campusReviewResponse,campusGrantFlag,campusIssueReview,campusRevokeReview,
  type CampusIssueReview,type CampusRevokeReview} from './campus-grant-operation-contracts';

const base=(school:string,campus:string)=>'/api/v1/schools/'+campusGrantId.parse(school)+'/campuses/'+campusGrantId.parse(campus);
export async function currentCampusManager(raw:string){
  const school=campusGrantId.safeParse(raw);
  if(!school.success)return null;
  const token=await sessionToken();
  if(!token)return null;
  try{
    const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===school.data);
    return rows.length===1&&rows[0].permissions.includes(CAMPUS_GRANT_MANAGER)?{school:rows[0],token}:null;
  }catch{return null;}
}
const privateCacheDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);

async function verifiedJson(result:Response,status:number,max:number):Promise<unknown>{
  const fail=()=>new Error('Unverified campus grant response');
  const cache=result.headers.get('cache-control')?.split(',').map(part=>part.trim().toLowerCase())??[];
  const distinct=new Set(cache);
  const mime=result.headers.get('content-type')?.trim()??'';
  const age=result.headers.get('age');
  const declared=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding');
  if(result.status!==status||result.redirected||result.headers.has('content-range')||
      !distinct.has('no-store')||distinct.size!==cache.length||cache.some(directive=>!privateCacheDirectives.has(directive))||
      (age!==null&&age!=='0')||(encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)||
      (declared!==null&&(!/^\d{1,6}$/.test(declared)||Number(declared)>max))||!result.body){
    void result.body?.cancel().catch(()=>{});
    throw fail();
  }
  const reader=result.body.getReader();
  const bytes=new Uint8Array(max);
  let offset=0;
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      if(value.byteLength>max-offset)throw fail();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(declared!==null&&offset!==Number(declared))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    // Detect ambiguous repeated properties only after JSON grammar validation.
    // Match complete strings so quoted braces, escaped quotes and commas do not
    // get treated as structure, and compare decoded property names.
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(token[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();
      fields.add(name);
    }
    return parsed;
  }finally{
    void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}


export async function reviewKnownCampusGrant(token:string,school:string,campus:string,subject:string,operationId:string){
  return campusReviewResponse.parse(await verifiedJson(await response(base(school,campus)+'/access-grant-review',token,
    {subject:knownCampusGrantSubject.parse(subject),operationId:campusGrantId.parse(operationId)},'POST'),200,512));
}
async function flag(reply:Response,id:string,status:number){
  const exact=campusGrantFlag.parse(await verifiedJson(reply,status,512));
  if(exact.id!==id)throw new Error('Wrong grant reference');
  return exact;
}
const body=(r:CampusIssueReview)=>({subject:r.subject,operationId:r.operationId,reviewFingerprint:r.reviewFingerprint});
export async function issueReviewedCampusGrant(token:string,raw:CampusIssueReview){
  const r=campusIssueReview.parse(raw),reply=await response(base(r.school,r.campus)+'/access-grants',token,body(r),'POST');
  if(reply.status!==200&&reply.status!==201){void reply.body?.cancel().catch(()=>{});throw new Error('Unexpected issue status');}
  const recorded=await flag(reply,r.operationId,reply.status);
  if(reply.status===201&&recorded.revoked)throw new Error('New issue cannot already be revoked');
  return recorded;
}
// This POST is read-only by the native contract; exact intent and current target
// generation are independently proved. It is not a retry or author identity.
export async function readReviewedCampusIssue(token:string,raw:CampusIssueReview){
  const r=campusIssueReview.parse(raw);
  return flag(await response(base(r.school,r.campus)+'/access-grant-receipt',token,body(r),'POST'),r.operationId,200);
}
export async function readKnownCampusGrant(token:string,school:string,campus:string,grant:string){
  const id=campusGrantId.parse(grant);
  return flag(await response(base(school,campus)+'/access-grants/'+id,token),id,200);
}
export async function revokeReviewedCampusGrant(token:string,raw:CampusRevokeReview){
  const r=campusRevokeReview.parse(raw),recorded=await flag(await response(base(r.school,r.campus)+'/access-grants/'+r.grant+'/revocation',
    token,undefined,'PUT'),r.grant,200);
  if(!recorded.revoked)throw new Error('Unverified terminal flag');
  return recorded;
}
