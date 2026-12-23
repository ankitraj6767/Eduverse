import 'server-only';
import { z } from 'zod';
import { memberships, response } from './api';
import { ROLE_MANAGE_PERMISSION } from './contracts';
import { sessionToken } from './auth';
import { roleCapabilities } from './role-capabilities-api';

const MAX_BYTES=32*1024;
const invalid=()=>Error('Unverified exact school role');
export const exactRoleId=z.string().refine(value=>value.length===36&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(value)&&value!=='00000000-0000-0000-0000-000000000000');
const exactRoleSchema=z.strictObject({
  id:exactRoleId,
  label:z.string().min(1).max(100).refine(value=>value.trim().length>0),
  permissions:z.array(z.string().min(1).max(80)).max(200).refine(values=>new Set(values).size===values.length),
  revision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);

export function parseExactRoleJson(raw:string):unknown{
  if(new TextEncoder().encode(raw).byteLength>MAX_BYTES)throw invalid();
  const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
  for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
    if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
    if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
    if(token[0][0]!=='"'){
      if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
      continue;
    }
    property.lastIndex=token.index+token[0].length;
    if(property.test(raw)){const name:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(name))throw invalid();set.add(name);}
  }
  return JSON.parse(raw);
}

async function readRole(reply:Response){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||(coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>MAX_BYTES))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();
  if(!reader)throw invalid();
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_BYTES)throw invalid();text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return exactRoleSchema.parse(parseExactRoleJson(text+decoder.decode()));
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}

// This exact current definition says nothing about member assignment,
// grantability or which earlier operation produced a revision.
export async function exactSchoolRole(token:string,schoolId:string,roleId:string){
  if(!exactRoleId.safeParse(schoolId).success||!exactRoleId.safeParse(roleId).success)throw invalid();
  if(await sessionToken()!==token)throw invalid();
  const item=await readRole(await response('/api/v1/schools/'+schoolId+'/roles/'+roleId,token));
  if(item.id!==roleId||await sessionToken()!==token)throw invalid();
  return item;
}

export async function currentKnownRoleManager(token:string,schoolId:string){
  if(!exactRoleId.safeParse(schoolId).success||await sessionToken()!==token)return null;
  const list=await memberships(token,{requireCompleteResponse:true});
  if(await sessionToken()!==token)return null;
  if(new Set(list.map(item=>item.id)).size!==list.length)return null;
  const school=list.find(item=>item.id===schoolId);
  return school?.permissions.includes(ROLE_MANAGE_PERMISSION)?school:null;
}

export async function knownRoleCapabilities(token:string,schoolId:string){
  if(!exactRoleId.safeParse(schoolId).success||await sessionToken()!==token)throw invalid();
  const catalog=await roleCapabilities(token,schoolId);
  if(await sessionToken()!==token)throw invalid();
  return catalog;
}
