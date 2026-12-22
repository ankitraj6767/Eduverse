import 'server-only';
import {ApiError,memberships,response} from './api';
import {createHash} from 'node:crypto';
import {decodeJwt} from 'jose';
import {canReviewStaffIntake,staffIntakePath,staffIntakeAvailability,staffIntakeNonce,staffIntakeInput,staffIntakeReview,staffIntakeReceipt,
  matchesStaffIntakeReview,matchesStaffIntakeReceipt,type StaffIntakeScope,type StaffIntakeReview} from './reviewed-staff-intake-contracts';
import type {z} from 'zod';

export class UnverifiedStaffIntake extends ApiError{constructor(){super(502);}}
export async function currentStaffIntakeAuthority(token:string,school:string){
  const matches=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===school);
  return matches.length===1&&canReviewStaffIntake(matches[0].permissions);
}
// The exact private review includes at most a single applicant display name,
// reference and bounded immutable pipeline labels. Never log or persist raw JSON.
export async function staffIntakePrivateJson(res:Response,statuses:readonly number[]):Promise<unknown>{
  const fail=()=>new UnverifiedStaffIntake(),length=res.headers.get('content-length'),age=res.headers.get('age'),
    encoding=res.headers.get('content-encoding')?.trim().toLowerCase(),bound=8192;
  // Fetch has already decoded a supported content-encoding. Bound the
  // decoded bytes; Content-Length is meaningful as that size only for identity.
  const identity=encoding===undefined||encoding==='identity';
  if(!statuses.includes(res.status)||res.redirected||res.headers.has('content-range')||
    res.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||(age!==null&&age!=='0')||
    (!identity&&!['gzip','deflate','br'].includes(encoding??''))||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(res.headers.get('content-type')?.trim()??'')||
    (length!==null&&(!/^\d{1,4}$/.test(length)||Number(length)>bound))||!res.body){
    void res.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=res.body.getReader(),bytes=new Uint8Array(bound);let offset=0;
  try{
    for(;;){const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>bound-offset)throw fail();bytes.set(value,offset);offset+=value.byteLength;}
    if(identity&&length!==null&&offset!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset)),parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;if(!property.test(raw))continue;
      const name:string=JSON.parse(token[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
    }
    return parsed;
  }catch{throw fail();}finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function readStaffIntakeAvailability(token:string,school:string,pipeline:string){
  const raw=await staffIntakePrivateJson(await response(staffIntakePath(school,pipeline)+'/availability',token),[200]);
  const available=staffIntakeAvailability.safeParse(raw);
  if(!available.success||available.data.schoolId!==school||available.data.pipelineId!==pipeline)throw new UnverifiedStaffIntake();
  return available.data;
}
export async function readStaffIntakeReview(token:string,scope:StaffIntakeScope,raw:z.input<typeof staffIntakeInput>){
  const input=staffIntakeInput.parse(raw),reply=await staffIntakePrivateJson(await response(staffIntakePath(scope.school,scope.pipelineId)+'/review',
    token,input,'POST'),[200]);
  const review=staffIntakeReview.safeParse(reply);
  if(!review.success||!matchesStaffIntakeReview(scope,review.data,input))throw new UnverifiedStaffIntake();
  return review.data;
}
// Current native membership/availability has authenticated this exact bearer
// before the caller sends or reads a receipt. Decode only its bound subject;
// never use an unverified token to authorize a request.
export function expectedStaffIntakeCaseId(token:string,scope:StaffIntakeScope,rawOperation:string){
  const operation=staffIntakeNonce.parse(rawOperation),actor=decodeJwt(token).sub;
  if(typeof actor!=='string'||actor.length===0||actor.length>255||/[\u0000\p{Cs}]/u.test(actor))throw new UnverifiedStaffIntake();
  const digest=createHash('sha256');
  for(const value of ['eduverse-reviewed-staff-intake-v1:destination',actor,scope.school,scope.pipelineId,operation]){
    const bytes=Buffer.from(value,'utf8'),length=Buffer.alloc(4);length.writeUInt32BE(bytes.length);
    digest.update(length).update(bytes);
  }
  const result=digest.digest().subarray(0,16);
  result[6]=(result[6]&15)|128;result[8]=(result[8]&63)|128;
  const hex=result.toString('hex');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
export async function submitStaffIntake(token:string,scope:StaffIntakeScope,review:StaffIntakeReview){
  const {reference,applicantName,expectedFingerprint,operationId}=review;
  const expectedCaseId=expectedStaffIntakeCaseId(token,scope,operationId);
  const reply=await staffIntakePrivateJson(await response(staffIntakePath(scope.school,scope.pipelineId)+'/confirm',token,
    {reference,applicantName,expectedFingerprint,operationId},'POST'),[200,201]);
  const receipt=staffIntakeReceipt.safeParse(reply);
  if(!receipt.success||!matchesStaffIntakeReceipt(scope,operationId,receipt.data)||
    receipt.data.caseId!==expectedCaseId)throw new UnverifiedStaffIntake();
  return receipt.data;
}
export async function readStaffIntakeReceipt(token:string,scope:StaffIntakeScope,operation:string){
  const nonce=staffIntakeNonce.parse(operation),expectedCaseId=expectedStaffIntakeCaseId(token,scope,nonce);
  const reply=await staffIntakePrivateJson(await response(staffIntakePath(scope.school,scope.pipelineId)+'/receipts/'+nonce,token),[200]);
  const receipt=staffIntakeReceipt.safeParse(reply);
  if(!receipt.success||!matchesStaffIntakeReceipt(scope,nonce,receipt.data)||
    receipt.data.caseId!==expectedCaseId)throw new UnverifiedStaffIntake();
  return receipt.data;
}
