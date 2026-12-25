import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {sessionToken} from './auth';
import {membershipSchema} from './contracts';
import {readPrivatePageJson} from './custom-page-private-wire';
import {exactMarkMetadataScope,exactMarkMetadata,markMetadataApiPath,metadataGrants,type ExactMarkMetadataScope,type MarkMetadataObservation} from './exam-mark-session-metadata-contracts';

const memberSchema=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
export async function currentMetadataMember(token:string,school:string){
  if(token!==await sessionToken())return null;
  const rows=z.array(memberSchema).max(400).parse(await readPrivatePageJson(await response('/api/v1/me/schools',token),[200]));
  if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length)return null;
  const row=rows.find(row=>row.id===school);
  if(!row||new Set(row.permissions).size!==row.permissions.length||!metadataGrants(row.permissions).length||
    token!==await sessionToken())return null;
  return row;
}
const directives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
const encodings=new Set(['identity','gzip','br','deflate']);
const limit=8192;
const invalid=()=>Error('Unverified exact examination metadata');
export async function readMarkMetadata(reply:Response){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase());
  const mime=h.get('content-type')?.trim()??'',age=h.get('age'),length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    new Set(cache).size!==cache.length||cache.some(v=>!directives.has(v))||(age!==null&&age!=='0')||
    (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,5})$/.test(length)||Number(length)>limit))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)||!reply.body){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  let finished=false,timer:ReturnType<typeof setTimeout>|undefined;
  const read=async()=>{
    let raw='',size=0;
    while(true){
      const next=await reader.read();if(next.done){finished=true;break;}
      size+=next.value.byteLength;if(size>limit)throw invalid();raw+=decoder.decode(next.value,{stream:true});
    }
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    raw+=decoder.decode();
    // Native has one decimal field (maximumPoints), not integer-only JSON.
    // Validate original decimal lexemes before JS can round excess digits.
    const seen=new Set<string>(),property=/\s*:/y;let depth=0;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
      const value=token[0];
      if(value==='{'){if(++depth!==1)throw invalid();continue;}
      if(value==='}'){if(--depth!==0)throw invalid();continue;}
      if(value==='['||value===']')throw invalid();
      if(value[0]!=='"'){
        if(!/^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$/.test(value))throw invalid();
        continue;
      }
      property.lastIndex=token.index+value.length;
      if(property.test(raw)){const name:string=JSON.parse(value);if(depth!==1||seen.has(name))throw invalid();seen.add(name);}
    }
    if(depth!==0)throw invalid();
    return exactMarkMetadata.parse(JSON.parse(raw));
  };
  try{return await Promise.race([read(),new Promise<never>((_,reject)=>{timer=setTimeout(()=>reject(invalid()),8000);})]);}
  finally{if(timer!==undefined)clearTimeout(timer);if(!finished)void reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function observeMarkMetadata(token:string,raw:ExactMarkMetadataScope):Promise<MarkMetadataObservation>{
  const scope=exactMarkMetadataScope.parse(raw),before=await currentMetadataMember(token,scope.school);
  if(!before)return {kind:'unavailable'};
  // The native exact point, not a list, proves current module and either
  // manager or the exact assigned mark-operator authority.
  const value=await readMarkMetadata(await response(markMetadataApiPath(scope),token));
  if(value.id!==scope.exam)return {kind:'unavailable'};
  const after=await currentMetadataMember(token,scope.school);
  if(!after||before.id!==after.id||before.slug!==after.slug||before.displayName!==after.displayName||
    !metadataGrants(before.permissions).some(g=>after.permissions.includes(g)))return {kind:'unavailable'};
  return {kind:'found',value};
}
