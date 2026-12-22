import 'server-only';
import {response} from './api';
import {classStaffAccount,classStaffScope,CLASS_STAFF_PAGE_SIZE,exactClassStaffInspection,
  verifyClassStaffPage,type ClassStaffScope} from './class-staff-inspection-contracts';

const path=(raw:ClassStaffScope)=>{
  const {school,year,cls}=classStaffScope.parse(raw);
  return '/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/staff';
};
const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);

async function readPrivateJson(result:Response,max:number):Promise<unknown>{
  const fail=()=>new Error('Unverified class staff information');
  const directives=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase())??[];
  const distinct=new Set(directives);
  const mime=result.headers.get('content-type')?.trim()??'';
  const age=result.headers.get('age'),length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=!encoding||encoding==='identity';
  if(result.status!==200||result.redirected||result.headers.has('content-range')||
    !distinct.has('no-store')||distinct.size!==directives.length||directives.some(value=>!privateCache.has(value))||
    (age!==null&&age!=='0')||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||!result.body){
    void result.body?.cancel().catch(()=>{});
    throw fail();
  }
  const reader=result.body.getReader(),bytes=new Uint8Array(max);
  let offset=0;
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      if(value.byteLength>max-offset)throw fail();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(identity&&length!==null&&offset!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const field:string=JSON.parse(token[0]),known=objects.at(-1);
      if(!known||known.has(field))throw fail();
      known.add(field);
    }
    return parsed;
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

export async function readClassStaffPage(token:string,scope:ClassStaffScope,after?:string){
  const query=new URLSearchParams({limit:String(CLASS_STAFF_PAGE_SIZE+1)});
  if(after!==undefined)query.set('after',classStaffAccount.parse(after));
  return verifyClassStaffPage(await readPrivateJson(await response(path(scope)+'?'+query,token),65536),after);
}

export async function readExactClassStaff(token:string,scope:ClassStaffScope,subject:string){
  const query=new URLSearchParams({subject:classStaffAccount.parse(subject)});
  return exactClassStaffInspection.parse(await readPrivateJson(
    await response(path(scope)+'/inspection?'+query,token),512));
}
