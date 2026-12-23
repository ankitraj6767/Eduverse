import 'server-only';
import {z} from 'zod';
import {memberships} from './api';
import {sessionToken} from './auth';
const MAX_BYTES=4096;
const invalid=()=>Error('Unverified ordinary invitation acknowledgement');
export const ordinaryInviteId=z.uuid().refine(s=>s.length===36&&s===s.toLowerCase()&&s!=='00000000-0000-0000-0000-000000000000');
const exactIssuedInvitation=z.strictObject({id:ordinaryInviteId,token:z.string().length(43).regex(/^[A-Za-z0-9_-]{43}$/),expiresAt:z.iso.datetime({offset:true})});
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);

export function parseOrdinaryInvitationJson(raw:string):unknown{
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

export async function readIssuedInvitation(reply:Response){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==201||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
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
    return exactIssuedInvitation.parse(parseOrdinaryInvitationJson(text+decoder.decode()));
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}


export async function requireOrdinaryRevocation(reply:Response){
 const h=reply.headers,length=h.get('content-length'),age=h.get('age');
 if(reply.status!==204||reply.redirected||h.has('content-range')||h.has('transfer-encoding')||h.has('content-encoding')||
    (length!==null&&length!=='0')||(age!==null&&age!=='0')||reply.body!==null){void reply.body?.cancel().catch(()=>{});throw invalid();}
}
export async function currentOrdinaryInvitationManager(token:string,schoolId:string){
 if(!ordinaryInviteId.safeParse(schoolId).success||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===schoolId);
 return school?.permissions.includes('schools.roles.manage')?school:null;
}
