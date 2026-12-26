import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {response} from './api';
import {membershipSchema} from './contracts';
import {HELPDESK_CONFIGURE,staffHelpdeskCaps,staffHelpdeskCategory,staffHelpdeskId,staffHelpdeskPath} from './staff-helpdesk-contracts';

const issuer='eduverse-web',audience='eduverse-helpdesk-category-observation-v1',ttl='7m';
const scopeSchema=z.strictObject({school:staffHelpdeskId,category:staffHelpdeskId,code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/)});
type Scope=z.output<typeof scopeSchema>;
const evidence=scopeSchema.extend({binding:z.string().regex(/^[a-f0-9]{64}$/)});
const binding=(token:string)=>createHash('sha256').update(audience).update('\0').update(token).digest('hex');

export const categoryObservationQuery=z.strictObject({selection:z.string().min(1).max(1600)});
export function categoryObservationPath(school:string,selection:string){
  return staffHelpdeskPath(school,'categories')+'/current?'+new URLSearchParams({selection:categoryObservationQuery.parse({selection}).selection});
}
export async function sealCategoryObservation(key:Uint8Array,token:string,scope:Scope){
  return new EncryptJWT(evidence.parse({...scope,binding:binding(token)})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openCategoryObservation(key:Uint8Array,token:string,school:string,selection:string){
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=evidence.parse({school:payload.school,category:payload.category,code:payload.code,binding:payload.binding});
    return parsed.binding===binding(token)&&parsed.school===staffHelpdeskId.parse(school)?{school:parsed.school,category:parsed.category,code:parsed.code}:null;
  }catch{return null;}
}

// This reader accepts only a bounded complete private JSON representation.
const directives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
async function completePrivate(r:Response,max=8192,exactCategory?:string){
  const cache=r.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase())??[];
  const unique=new Set(cache),age=r.headers.get('age'),encoding=r.headers.get('content-encoding'),length=r.headers.get('content-length');
  const fail=()=>Error('Unverified exact category response');
  if(r.status!==200||r.redirected||r.headers.has('content-range')||!unique.has('no-store')||unique.size!==cache.length||
     cache.some(v=>!directives.has(v))||(age!==null&&age!=='0')||(encoding!==null&&encoding.trim().toLowerCase()!=='identity')||
     (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||
     !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(r.headers.get('content-type')?.trim()??'')){
    void r.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=r.body?.getReader(),buffer=new Uint8Array(max);let size=0;
  try{
    if(!reader)throw fail();
    for(;;){const {done,value}=await reader.read();if(done)break;if(value.byteLength>max-size)throw fail();
      buffer.set(value,size);size+=value.byteLength;}
    if(length!==null&&Number(length)!==size)throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(buffer.subarray(0,size));
    const parsed:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;
    let exactIdSeen=false,exactRevisionSeen=false;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(match[0]==='{'){objects.push(new Set());continue;}
      if(match[0]==='}'){objects.pop();continue;}
      property.lastIndex=match.index+match[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(match[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
      if(exactCategory!==undefined&&objects.length===1){
        const value=raw.slice(property.lastIndex);
        if(name==='revision'){
          // Check the original JSON number lexeme before trusting the JS number.
          const integer=/^[ \t\r\n]*(0|[1-9][0-9]{0,15})(?=[ \t\r\n]*[,}])/.exec(value)?.[1];
          if(integer===undefined||BigInt(integer)>BigInt(Number.MAX_SAFE_INTEGER))throw fail();
          exactRevisionSeen=true;
        }
        if(name==='id'){
          const spelling=/^[ \t\r\n]*("[a-f0-9-]{36}")(?=[ \t\r\n]*[,}])/.exec(value)?.[1];
          if(spelling!==JSON.stringify(exactCategory))throw fail();
          exactIdSeen=true;
        }
      }
    }
    if(exactCategory!==undefined&&(!exactIdSeen||!exactRevisionSeen))throw fail();
    return parsed;
  }finally{if(reader){await reader.cancel().catch(()=>{});reader.releaseLock();}}
}
export async function currentCategoryManager(token:string,school:string){
  const id=staffHelpdeskId.parse(school);
  const rows=z.array(membershipSchema.strict()).max(200).parse(await completePrivate(await response('/api/v1/me/schools',token),65536));
  if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length||
     rows.some(row=>new Set(row.permissions).size!==row.permissions.length))return null;
  const current=rows.find(row=>row.id===id);
  if(!current||!current.permissions.includes(HELPDESK_CONFIGURE))return null;
  const caps=staffHelpdeskCaps.parse(await completePrivate(await response('/api/v1/schools/'+id+'/helpdesk/capabilities',token)));
  return caps.canConfigure?current:null;
}
export async function readCategoryObservation(token:string,selection:Scope){
  const scope=scopeSchema.parse(selection);
  const raw=await completePrivate(await response('/api/v1/schools/'+scope.school+'/helpdesk/categories/'+scope.category,token),8192,scope.category);
  const row=staffHelpdeskCategory.parse(raw);
  if((raw as {id:string}).id!==scope.category||row.id!==scope.category||row.code!==scope.code)throw Error('Unverified exact category identity');
  // The shared category parser normalizes its label. Do not silently turn
  // a differently spelled observed wire value into an exact display.
  if((raw as {label:string}).label!==row.label)throw Error('Unverified exact category label');
  return row;
}
