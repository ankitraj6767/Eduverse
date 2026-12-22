import 'server-only';
import {memberships,response} from './api';
import {sessionToken} from './auth';
import {canInspectClassStaff,classStaffAccount,type ClassStaffScope} from './class-staff-inspection-contracts';
import {classStaffChangeReview,classStaffOperation,classStaffChangeReceipt,reviewedClassStaffScope,reviewedClassStaffSnapshot,matchesClassStaffReceipt,
  type ClassStaffChangeReview} from './class-staff-reviewed-contracts';

// This helper is intentionally limited to the reviewed feature. The legacy
// exact read-only view is unchanged. Native endpoints reprove their own grants.
export async function currentReviewedClassStaffSchool(raw:ClassStaffScope){
  const scope=reviewedClassStaffScope.safeParse(raw);
  if(!scope.success)return null;
  const token=await sessionToken();
  if(!token)return null;
  try{
    const rows=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===scope.data.school);
    if(rows.length!==1||!canInspectClassStaff(rows[0].permissions))return null;
    return {school:rows[0],token};
  }catch{return null;}
}

const path=(raw:ClassStaffScope)=>{
  const {school,year,cls}=reviewedClassStaffScope.parse(raw);
  return '/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/staff/reviewed';
};
const privateCacheDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);

async function verifiedJson(result:Response,status:number,max:number):Promise<unknown>{
  const fail=()=>new Error('Unverified reviewed class staff response');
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


export async function readReviewedClassStaff(token:string,scope:ClassStaffScope,subject:string){
  const query=new URLSearchParams({subject:classStaffAccount.parse(subject)});
  return reviewedClassStaffSnapshot.parse(await verifiedJson(await response(path(scope)+'/inspection?'+query,token),200,512));
}
export async function submitReviewedClassStaff(token:string,review:ClassStaffChangeReview){
  const exact=classStaffChangeReview.parse(review);
  const result=await response(path(exact.scope),token,{operationId:exact.operationId,subject:exact.subject,
    expectedRevision:exact.snapshot.revision,expectedState:exact.snapshot.state,desiredState:exact.desiredState},'POST');
  if(result.status!==200&&result.status!==201){void result.body?.cancel().catch(()=>{});throw new Error('Unexpected operation response');}
  const receipt=classStaffChangeReceipt.parse(await verifiedJson(result,result.status,4096));
  if(!matchesClassStaffReceipt(receipt,exact))throw new Error('Wrong operation receipt');
  return receipt;
}
export async function readClassStaffOperation(token:string,scope:ClassStaffScope,operationId:string){
  const id=classStaffOperation.parse(operationId);
  const receipt=classStaffChangeReceipt.parse(await verifiedJson(await response(path(scope)+'/'+id,token),200,4096));
  if(receipt.operationId!==id)throw new Error('Wrong operation identifier');
  return receipt;
}
