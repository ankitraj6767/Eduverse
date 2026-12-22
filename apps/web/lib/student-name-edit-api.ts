import 'server-only';
import {response} from './api';
import {schoolIdSchema} from './contracts';
import {studentRecordSchema,type StudentRevision} from './student-record-contracts';
const path=(school:string,student:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school)+'/students/'+schoolIdSchema.parse(student);

// The native exact student GET and PUT explicitly return no-store. Apply
// the bounded decoded-byte and strict duplicate-key proof only to this
// name-edit workflow, not all existing profile readers.
const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
const decodedEncodings=new Set(['identity','gzip','deflate','br']);
// Fetch delivers decoded bytes for known Content-Encoding. Bound decoded
// length regardless of transfer encoding; compare wire length only identity.
async function readStudentWire(result:Response):Promise<unknown>{
  const max=4096;
  const fail=()=>new Error('Unverified exact student record response');
  const cache=result.headers.get('cache-control'),directives=cache?.split(',').map(v=>v.trim().toLowerCase())??[];
  const distinct=new Set(directives),age=result.headers.get('age'),length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=encoding===undefined||encoding==='identity';
  const mime=result.headers.get('content-type')?.trim()??'';
  const reader=result.body?.getReader();
  try{
    if(result.status!==200||result.redirected||result.headers.has('content-range')||
        (!distinct.has('no-store')||distinct.size!==directives.length||
          directives.some(value=>!privateCache.has(value)))||
        (age!==null&&age!=='0')||(encoding!==undefined&&!decodedEncodings.has(encoding))||
        (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||
        (!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)))throw fail();
    if(!reader)throw fail();
    const bytes=new Uint8Array(max);let offset=0;
    for(;;){
      const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>max-offset)throw fail();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(identity&&length!==null&&offset!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      // The only native numeric field is the exact nonnegative revision.
      // Reject the original lexeme before JSON.parse can round a fraction.
      if(token[0][0]!=='"'){
        if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw fail();
        continue;
      }
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const field:string=JSON.parse(token[0]),known=objects.at(-1);
      if(!known||known.has(field))throw fail();
      known.add(field);
    }
    return JSON.parse(raw) as unknown;
  }finally{if(reader){void reader.cancel().catch(()=>{});reader.releaseLock();}}
}



export async function exactStudentNameRead(token:string,school:string,student:string){
  const record=studentRecordSchema.strict().parse(await readStudentWire(await response(path(school,student),token)));
  if(record.id!==student)throw Error('Unverified exact student record');
  return record;
}
export async function exactStudentNameWrite(token:string,school:string,student:string,body:StudentRevision){
  const record=studentRecordSchema.strict().parse(await readStudentWire(await response(path(school,student),token,body,'PUT')));
  if(record.id!==student)throw Error('Unverified exact student record');
  return record;
}
