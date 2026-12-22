import 'server-only';
import { response } from './api';
import { z } from 'zod';
import { schoolIdSchema } from './contracts';

import { moduleKeySchema, moduleSettingSchema, moduleSettingsSchema } from './school-module-contracts';
export { moduleKeySchema, moduleSettingSchema, type ModuleSetting } from './school-module-contracts';
const base = (id: string) => '/api/v1/schools/' + schoolIdSchema.parse(id) + '/modules';

const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
const decodedEncodings=new Set(['identity','gzip','deflate','br']);
// Fetch delivers decoded bytes for known Content-Encoding. Bound decoded
// length regardless of transfer encoding; compare wire length only identity.
export async function readModuleWire(result:Response,allowed:number[],json:boolean,requirePrivate:boolean,max=8192):Promise<unknown>{
  const fail=()=>new Error('Unverified exact module response');
  const cache=result.headers.get('cache-control'),directives=cache?.split(',').map(v=>v.trim().toLowerCase())??[];
  const distinct=new Set(directives),age=result.headers.get('age'),length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=encoding===undefined||encoding==='identity';
  const mime=result.headers.get('content-type')?.trim()??'';
  const reader=result.body?.getReader();
  try{
    if(!allowed.includes(result.status)||result.redirected||result.headers.has('content-range')||
        ((requirePrivate||cache!==null)&&(!distinct.has('no-store')||distinct.size!==directives.length||
          directives.some(value=>!privateCache.has(value))))||
        (age!==null&&age!=='0')||(encoding!==undefined&&!decodedEncodings.has(encoding))||
        (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||
        (json&&!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)))throw fail();
    if(!reader){
      if(json||(identity&&length!==null&&length!=='0'))throw fail();
      return null;
    }
    const bytes=new Uint8Array(max);let offset=0;
    for(;;){
      const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>max-offset)throw fail();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(identity&&length!==null&&offset!==Number(length))throw fail();
    if(!json)return null;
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

// The existing catalogue route has no explicit native Cache-Control contract.
// Request no-store via response(), reject any contradictory response header;
// do not require a header the legacy route and synthetic fixture omit.
export async function moduleSettings(token: string, school: string, options?:{requireCompleteResponse?:boolean}) {
  const result=await response(base(school),token);
  if(!options?.requireCompleteResponse)return moduleSettingsSchema.parse(await result.json());
  const rows=z.array(moduleSettingSchema.strict()).max(100).parse(await readModuleWire(result,[200],true,false,32768));
  if(new Set(rows.map(row=>row.key)).size!==rows.length||rows.some(row=>!Number.isSafeInteger(row.revision)))throw Error('Unverified module catalogue');
  return rows;
}

export class UnconfirmedModuleSetting extends Error {
  constructor() { super('Unconfirmed module setting'); }
}

export async function saveModuleSetting(token: string, school: string, key: string, enabled: boolean, expectedRevision: number) {
  const result = await response(base(school) + '/' + moduleKeySchema.parse(key), token, {enabled, expectedRevision}, 'PUT');
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new UnconfirmedModuleSetting();
  }
  const payload: unknown = await readModuleWire(result,[200],true,false).catch(() => { throw new UnconfirmedModuleSetting(); });
  const setting = moduleSettingSchema.strict().safeParse(payload);
  if (!setting.success || setting.data.key !== key || setting.data.enabled !== enabled ||
      setting.data.revision !== expectedRevision + 1) throw new UnconfirmedModuleSetting();
  return setting.data;
}
