import 'server-only';
import {z} from 'zod';
import {ApiError,memberships} from './api';
import {sessionToken} from './auth';
import {loadCase} from './admissions';
import {admissionEnrollment,enrollmentInput,type AdmissionCaseView} from './admission-contracts';

const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const reviewedNumber=z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}(?![\s\S])/);
const receiptSchema=admissionEnrollment.strict().extend({caseId:id,studentId:id,studentNumber:reviewedNumber});
const absenceSchema=z.strictObject({type:z.literal('about:blank'),title:z.literal('Not Found'),status:z.literal(404),instance:z.string()});
type Receipt=z.output<typeof receiptSchema>;
type Input=z.output<typeof enrollmentInput>;
const readGrants=['admissions.read','students.read'];
const writeGrants=[...readGrants,'admissions.enroll','students.create'];
export class EnrollmentNotSent extends Error {
  constructor(){super('Current enrollment could not be established');}
}
export class EnrollmentUnconfirmed extends Error {
  constructor(){super('Enrollment could not be independently confirmed');}
}
const pathFor=(school:string,caseId:string)=>'/api/v1/schools/'+id.parse(school)+'/admission-cases/'+id.parse(caseId)+'/enrollment';

async function current(token:string,school:string,writing:boolean){
  if(await sessionToken()!==token)throw new EnrollmentNotSent();
  const rows=await memberships(token,{requireCompleteResponse:true});
  const matches=rows.filter(row=>row.id===school);
  if(await sessionToken()!==token)throw new EnrollmentNotSent();
  if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length||matches.length!==1||!(writing?writeGrants:readGrants).every(grant=>matches[0].permissions.includes(grant)))throw new ApiError(403);
}

async function exactCase(token:string,school:string,caseId:string,revision?:number,previous?:AdmissionCaseView){
  if(await sessionToken()!==token)throw new EnrollmentNotSent();
  const row=await loadCase(token,school,caseId,true);
  if(await sessionToken()!==token)throw new EnrollmentNotSent();
  if(row.id!==caseId)throw new EnrollmentNotSent();
  if(row.outcome!=='ADMITTED')throw new ApiError(422);
  if(!Number.isSafeInteger(row.revision)||(revision!==undefined&&row.revision!==revision)||
    (previous&&(row.id!==previous.id||row.revision!==previous.revision||row.pipelineId!==previous.pipelineId||
      row.reference!==previous.reference||row.applicantName!==previous.applicantName||
      row.stageKey!==previous.stageKey||row.stageLabel!==previous.stageLabel)))throw new ApiError(409);
  return row;
}

async function privateJson(res:Response,status:200|404):Promise<unknown>{
  const fail=()=>new EnrollmentNotSent(),length=res.headers.get('content-length'),age=res.headers.get('age'),
    encoding=res.headers.get('content-encoding')?.trim().toLowerCase(),bound=4096;
  const identity=encoding===undefined||encoding==='identity';
  const media=status===404?'application/problem+json':'application/json';
  if(res.status!==status||res.redirected||res.headers.has('content-range')||
    res.headers.get('x-eduverse-enrollment-scope')!=='current-v1'||
    res.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||(age!==null&&age!=='0')||
    (!identity&&!['gzip','deflate','br'].includes(encoding??''))||
    !new RegExp('^'+media.replace('+','\\+')+'(?:\\s*;\\s*charset\\s*=\\s*(?:utf-8|"utf-8"))?$','i').test(res.headers.get('content-type')?.trim()??'')||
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
    for(const part of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(part[0]==='{'){objects.push(new Set());continue;}
      if(part[0]==='}'){objects.pop();continue;}
      property.lastIndex=part.index+part[0].length;if(!property.test(raw))continue;
      const key:string=JSON.parse(part[0]),fields=objects.at(-1);
      if(!fields||fields.has(key))throw fail();fields.add(key);
    }
    return parsed;
  }catch{throw fail();}finally{bytes.fill(0);void reader.cancel().catch(()=>{});reader.releaseLock();}
}

// The ordinary response() helper deliberately throws on 404. Only this exact
// private path needs to inspect the marked authorized absent receipt.
async function enrollmentResponse(token:string,school:string,caseId:string,input?:Input){
  const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(base.protocol))throw new EnrollmentNotSent();
  const path=pathFor(school,caseId);
  const res=await fetch(new URL(path,base.origin),{
    method:input?'PUT':'GET',headers:{Accept:'application/json, application/problem+json',Authorization:'Bearer '+token,
      ...(input?{'Content-Type':'application/json'}:{})},
    cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000),body:input?JSON.stringify(input):undefined,
  });
  if(res.status!==200&&(input||res.status!==404)){
    void res.body?.cancel().catch(()=>{});
    if(res.status>=200&&res.status<300)throw new EnrollmentNotSent();
    throw new ApiError(res.status);
  }
  if(res.status===404){
    const absence=absenceSchema.safeParse(await privateJson(res,404));
    if(!absence.success||absence.data.instance!==path)throw new EnrollmentNotSent();
    return null;
  }
  const parsed=receiptSchema.safeParse(await privateJson(res,200));
  if(!parsed.success||parsed.data.caseId!==caseId)throw new EnrollmentNotSent();
  return parsed.data;
}
function sameReceipt(left:Receipt,right:Receipt){
  return left.caseId===right.caseId&&left.studentId===right.studentId&&left.studentNumber===right.studentNumber&&left.enrolledAt===right.enrolledAt;
}
export async function readCurrentEnrollment(token:string,school:string,caseId:string){
  await current(token,school,false);
  const basis=await exactCase(token,school,caseId);
  const observed=await enrollmentResponse(token,school,caseId);
  await exactCase(token,school,caseId,basis.revision,basis);
  await current(token,school,false);
  return observed;
}
export async function enrollReviewedCase(token:string,school:string,caseId:string,input:Input,beforeSend:()=>void){
  if(!reviewedNumber.safeParse(input.studentNumber).success)throw new EnrollmentNotSent();
  await current(token,school,true);
  const basis=await exactCase(token,school,caseId,input.expectedRevision);
  const prior=await enrollmentResponse(token,school,caseId);
  await exactCase(token,school,caseId,basis.revision,basis);
  await current(token,school,true);
  if(prior){
    if(prior.studentNumber!==input.studentNumber)throw new ApiError(409);
    return prior; // Recorded relationship only; no replay mutation or causal claim.
  }
  beforeSend();
  let saved:Receipt|null;
  try{
    saved=await enrollmentResponse(token,school,caseId,input);
  }catch(error){
    if(error instanceof ApiError&&[400,401,403,404,409,422,429].includes(error.status))throw error;
    throw new EnrollmentUnconfirmed();
  }
  try{
    if(!saved||saved.studentNumber!==input.studentNumber)throw new EnrollmentUnconfirmed();
    await current(token,school,true);
    await exactCase(token,school,caseId,basis.revision,basis);
    const observed=await enrollmentResponse(token,school,caseId);
    await exactCase(token,school,caseId,basis.revision,basis);
    await current(token,school,true);
    if(!observed||!sameReceipt(saved,observed))throw new EnrollmentUnconfirmed();
    return observed;
  }catch{throw new EnrollmentUnconfirmed();}
}
