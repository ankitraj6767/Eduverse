import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {membershipSchema,ACADEMICS_MANAGE,ACADEMICS_READ} from './contracts';
import {curriculumCreateId,curriculumCreateYear,curriculumTermRecord,curriculumSubjectRecord,matchesCreatedRecord,
  sameCurriculumRecord,type CurriculumCreateScope,type CurriculumCreateSelection,type CurriculumCreateRecord} from './curriculum-create-review';

const allowedCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
async function privateJson(r:Response,status:number,max:number){
  const cache=r.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[],unique=new Set(cache);
  const length=r.headers.get('content-length'),encoding=r.headers.get('content-encoding'),age=r.headers.get('age');
  const fail=()=>Error('Unverified curriculum response');
  // Existing native catalogue contract omits an explicit cache header;
  // shared response() always requests cache:no-store. Reject conflicting
  // explicit cache/age claims rather than invent a new native requirement.
  if(r.status!==status||r.redirected||r.headers.has('content-range')||
    unique.size!==cache.length||cache.some(v=>!allowedCache.has(v))||(age!==null&&age!=='0')||
    (encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
    (length!==null&&(!/^\d{1,7}$/.test(length)||Number(length)>max))||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(r.headers.get('content-type')?.trim()??'')||!r.body){
    void r.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=r.body.getReader(),bytes=new Uint8Array(max);let size=0;
  try{
    for(;;){const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>max-size)throw fail();bytes.set(value,size);size+=value.byteLength;}
    if(length!==null&&size!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,size));
    const parsed:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(match[0]==='{'){objects.push(new Set());continue;}
      if(match[0]==='}'){objects.pop();continue;}
      property.lastIndex=match.index+match[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(match[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
    }
    return parsed;
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
const yearPath=(s:CurriculumCreateScope)=>'/api/v1/schools/'+s.school+'/academic-years';
const itemPath=(s:CurriculumCreateSelection)=>yearPath(s.scope)+'/'+s.scope.year+(s.draft.kind==='term'?'/terms':'/subjects');
function uniqueIds<T extends {id:string}>(rows:T[]){
  if(new Set(rows.map(r=>r.id)).size!==rows.length)throw Error('Ambiguous curriculum catalogue');
  return rows;
}
export async function currentCurriculumManager(token:string,scope:CurriculumCreateScope){
  const members=uniqueIds(z.array(membershipSchema.strict().extend({id:curriculumCreateId})).max(200).parse(
    await privateJson(await response('/api/v1/me/schools',token),200,262144)));
  if(members.some(m=>new Set(m.permissions).size!==m.permissions.length))throw Error('Unverified school permissions');
  const school=members.find(m=>m.id===scope.school);
  if(!school||![ACADEMICS_READ,ACADEMICS_MANAGE].every(p=>school.permissions.includes(p)))return null;
  const years=uniqueIds(z.array(curriculumCreateYear).max(200).parse(await privateJson(await response(yearPath(scope),token),200,131072)));
  return years.find(y=>y.id===scope.year)??null;
}
export async function readReviewedCurriculumRecords(token:string,selection:CurriculumCreateSelection):Promise<CurriculumCreateRecord[]>{
  const value=await privateJson(await response(itemPath(selection),token),200,262144);
  return selection.draft.kind==='term'?uniqueIds(z.array(curriculumTermRecord).max(100).parse(value)):
    uniqueIds(z.array(curriculumSubjectRecord).max(400).parse(value));
}
export async function submitReviewedCurriculum(token:string,selection:CurriculumCreateSelection){
  const r=await response(itemPath(selection),token,selection.draft.fields,'POST');
  const value=await privateJson(r,201,8192);
  const record=selection.draft.kind==='term'?curriculumTermRecord.parse(value):curriculumSubjectRecord.parse(value);
  if(!matchesCreatedRecord(selection.draft,record))throw Error('Unverified curriculum creation receipt');
  return record;
}
export function recordedCurriculumReceipt(rows:CurriculumCreateRecord[],receipt:CurriculumCreateRecord){
  const matches=rows.filter(row=>row.id===receipt.id);
  return matches.length===1&&sameCurriculumRecord(matches[0],receipt);
}
export function definitiveCurriculumRejection(error:unknown){
  return error instanceof ApiError&&[400,401,403,404,409].includes(error.status);
}
