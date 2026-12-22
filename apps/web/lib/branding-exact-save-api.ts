import 'server-only';
import {ApiError,response} from './api';
import {brandConfigurationSchema,schoolIdSchema,reviseBrandSchema} from './contracts';
import type {z} from 'zod';
const path=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school)+'/branding';

// The existing native branding contract has no explicit Cache-Control
// header requirement. Request no-store and reject any contradictory
// supplied directives, without rejecting the legacy route/fixture when
// no header is supplied.
const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
const decodedEncodings=new Set(['identity','gzip','deflate','br']);
// Fetch delivers decoded bytes for known Content-Encoding. Bound decoded
// length regardless of transfer encoding; compare wire length only identity.
async function readBrandWire(result:Response):Promise<unknown>{
  const max=16_384;
  const fail=()=>new Error('Unverified exact branding response');
  const cache=result.headers.get('cache-control'),directives=cache?.split(',').map(v=>v.trim().toLowerCase())??[];
  const distinct=new Set(directives),age=result.headers.get('age'),length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=encoding===undefined||encoding==='identity';
  const mime=result.headers.get('content-type')?.trim()??'';
  const reader=result.body?.getReader();
  try{
    if(result.status!==200||result.redirected||result.headers.has('content-range')||
        (cache!==null&&(!distinct.has('no-store')||distinct.size!==directives.length||
          directives.some(value=>!privateCache.has(value))))||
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
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset)),parsed:unknown=JSON.parse(raw);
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
  }finally{if(reader){void reader.cancel().catch(()=>{});reader.releaseLock();}}
}


type Brand=z.output<typeof brandConfigurationSchema>;
type BrandEvidence={kind:'available';data:Brand}|{kind:'forbidden'|'unavailable'};
export async function exactBrandRead(token:string,school:string,slug:string):Promise<BrandEvidence>{
  try{
    const data=brandConfigurationSchema.strict().parse(await readBrandWire(await response(path(school),token)));
    return data.slug===slug?{kind:'available',data}:{kind:'unavailable'};
  }catch(error){
    if(error instanceof ApiError&&error.status===401)throw error;
    return {kind:error instanceof ApiError&&[403,404].includes(error.status)?'forbidden':'unavailable'};
  }
}
export async function exactBrandWrite(token:string,school:string,body:z.output<typeof reviseBrandSchema>){
  return brandConfigurationSchema.strict().parse(await readBrandWire(await response(path(school),token,body,'PUT')));
}
