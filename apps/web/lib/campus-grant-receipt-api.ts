import 'server-only';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {campusId} from './campus-directory-contracts';

export const CAMPUS_ACCESS_MANAGE='campus_access.grants.manage';
const exactId=campusId.refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const knownCampusGrantReference=z.string().max(64).transform(value=>value.trim().toLowerCase()).pipe(exactId);
export const campusGrantQuery=z.strictObject({campus:z.string().max(64).optional(),grant:z.string().max(64).optional()});
const receiptSchema=z.strictObject({id:exactId,revoked:z.boolean()});
const MAX_RECEIPT_BYTES=512;

// The native DTO has exactly these two canonical ASCII JSON fields. Reject
// duplicate/escaped keys and additional properties even if JSON.parse would
// silently select the last key. Field order is immaterial.
const ws='[ \\t\\r\\n]*';
const idField='"id"'+ws+':'+ws+'"[0-9a-f-]{36}"';
const revokedField='"revoked"'+ws+':'+ws+'(?:true|false)';
const exactReceiptWire=new RegExp('^'+ws+'\\{'+ws+'(?:'+idField+ws+','+ws+revokedField+'|'+revokedField+ws+','+ws+idField+')'+ws+'\\}'+ws+'$(?![\\s\\S])');
const privateDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);

export function campusGrantReceiptPath(school:string,campus?:string,grant?:string){
  const base='/workspace/'+exactId.parse(school)+'/campus-grant-receipt';
  if(grant!==undefined&&campus===undefined)throw new Error('Exact campus selection required');
  const query=new URLSearchParams();
  if(campus!==undefined)query.set('campus',exactId.parse(campus));
  if(grant!==undefined)query.set('grant',exactId.parse(grant));
  return query.size?base+'?'+query.toString():base;
}

export class UnverifiedCampusGrantReceipt extends Error {
  constructor(){super('Unverified exact campus grant receipt');}
}

function privateWire(result:Response){
  const directives=result.headers.get('cache-control')?.split(',').map(part=>part.trim().toLowerCase())??[];
  const mime=result.headers.get('content-type')??'';
  const age=result.headers.get('age');
  const encoding=result.headers.get('content-encoding');
  const length=result.headers.get('content-length');
  return result.status===200&&!result.redirected&&!result.headers.has('content-range')&&
    /^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*utf-8)?$/i.test(mime)&&
    directives.includes('no-store')&&directives.every(part=>privateDirectives.has(part))&&
    new Set(directives).size===directives.length&&(age===null||age==='0')&&
    (encoding===null||encoding.toLowerCase()==='identity')&&
    (length===null||(/^(?:0|[1-9][0-9]{0,2})$/.test(length)&&Number(length)<=MAX_RECEIPT_BYTES));
}

async function exactReceipt(result:Response,grant:string){
  if(!privateWire(result)){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedCampusGrantReceipt();
  }
  const reader=result.body?.getReader();
  if(!reader)throw new UnverifiedCampusGrantReceipt();
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    let size=0,text='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>MAX_RECEIPT_BYTES)throw new UnverifiedCampusGrantReceipt();
      text+=decoder.decode(value,{stream:true});
    }
    const length=result.headers.get('content-length');
    if(length!==null&&Number(length)!==size)throw new UnverifiedCampusGrantReceipt();
    text+=decoder.decode();
    if(!exactReceiptWire.test(text))throw new UnverifiedCampusGrantReceipt();
    const receipt=receiptSchema.parse(JSON.parse(text) as unknown);
    if(receipt.id!==grant)throw new UnverifiedCampusGrantReceipt();
    return receipt;
  }catch{
    throw new UnverifiedCampusGrantReceipt();
  }finally{
    void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}

export async function readCampusGrantReceipt(token:string,school:string,campus:string,grant:string){
  const schoolId=exactId.parse(school),campusRef=exactId.parse(campus),grantRef=exactId.parse(grant);
  // The native endpoint rechecks both modules, exact manager and grant in
  // its own scoped statement. Never fall back to the directory or assigned view.
  const result=await response('/api/v1/schools/'+schoolId+'/campuses/'+campusRef+'/access-grants/'+grantRef,token);
  const receipt=await exactReceipt(result,grantRef);
  // Drop even an exact receipt if the current workspace no longer proves
  // this one manager membership. No broad capability or role discovery.
  const current=(await memberships(token,{requireCompleteResponse:true})).filter(member=>member.id===schoolId);
  if(current.length!==1||!current[0].permissions.includes(CAMPUS_ACCESS_MANAGE))throw new ApiError(403);
  return receipt;
}
