import 'server-only';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from './auth';
import {TRANSPORT_STOP_LIMIT} from './transport-staff-contracts';
import {activeIssueReceipt,exactIssueStop,issueCanonicalId,issueOperationId,knownIssueSubject,publishedIssueRoute,recordedIssueReceipt,reviewedIssueRevision} from './transport-supervisor-issue';

// Fail closed on incomplete or ambiguous current memberships. The native
// receipt endpoint independently rechecks the exact original issuer.
export async function currentIssueSchool(raw:string){
  const id=issueCanonicalId.safeParse(raw);
  if(!id.success)notFound();
  const token=await sessionToken();
  if(!token)redirect('/workspace');
  const rows=await memberships(token,{requireCompleteResponse:true}).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    notFound();
  });
  const matched=rows.filter(row=>row.id===id.data);
  if(matched.length!==1)notFound();
  return {school:matched[0],token};
}
const routePath=(school:string,route:string)=>'/api/v1/schools/'+issueCanonicalId.parse(school)+'/transport/routes/'+issueCanonicalId.parse(route);
const grants=(school:string,route:string)=>routePath(school,route)+'/supervisors';
const issues=(school:string,route:string)=>routePath(school,route)+'/supervisor-issues';

const privateCacheDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);

async function verifiedJson(result:Response,status:number,max:number):Promise<unknown>{
  const fail=()=>new Error('Unverified transport supervisor response');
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

const issueDetail=z.strictObject({route:publishedIssueRoute,stops:z.array(exactIssueStop).max(TRANSPORT_STOP_LIMIT)})
  .refine(({stops})=>stops.every((stop,index)=>stop.position===index+1)&&new Set(stops.map(({id})=>id)).size===stops.length);

export async function verifySupervisorIssueScope(token:string,school:string,route:string){
  // Existing independent exact route supervisor authority; no member catalogue.
  z.array(activeIssueReceipt).max(1).parse(await verifiedJson(
    await response(grants(school,route)+'?limit=1',token),200,4096));
}

export async function readPublishedIssueRoute(token:string,school:string,route:string){
  const detail=issueDetail.parse(await verifiedJson(await response(routePath(school,route),token),200,65536));
  if(detail.route.id!==route)throw new Error('Wrong reviewed route');
  return detail.route;
}

export async function currentPublishedIssueRoute(token:string,school:string,route:string){
  const published=await readPublishedIssueRoute(token,school,route);
  await verifySupervisorIssueScope(token,school,route);
  return published;
}

export async function createReviewedIssueGrant(token:string,school:string,route:string,operationId:string,subject:string,expectedRouteRevision:number){
  const exact={operationId:issueOperationId.parse(operationId),subject:knownIssueSubject.parse(subject),
    expectedRouteRevision:reviewedIssueRevision.parse(expectedRouteRevision)};
  const result=await response(issues(school,route),token,exact,'POST');
  if(result.status!==200&&result.status!==201){
    void result.body?.cancel().catch(()=>{});throw new Error('Unexpected reviewed operation response');
  }
  const receipt=recordedIssueReceipt.parse(await verifiedJson(result,result.status,4096));
  if(receipt.operationId!==exact.operationId||receipt.subject!==exact.subject||
    receipt.expectedRouteRevision!==exact.expectedRouteRevision||(result.status===201&&receipt.revoked))
    throw new Error('Unverified reviewed grant receipt');
  return receipt;
}

export async function readRecordedIssueGrant(token:string,school:string,route:string,operationId:string){
  const operation=issueOperationId.parse(operationId);
  const receipt=recordedIssueReceipt.parse(await verifiedJson(
    await response(issues(school,route)+'/'+operation,token),200,4096));
  if(receipt.operationId!==operation)throw new Error('Wrong recorded operation');
  return receipt;
}
