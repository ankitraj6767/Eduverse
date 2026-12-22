import {customPublicPageDocument} from './custom-public-page-contracts.ts';
const MAX_INPUT=24*1024,MAX_REPLY=64*1024;
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
const invalid=()=>Error('Invalid exact custom page wire');
export function parseExactPageJson(raw:string,limit=MAX_INPUT):unknown{
  if(new TextEncoder().encode(raw).byteLength>limit)throw invalid();
  const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
  for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
    if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
    if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
    // All numbers in the closed native v1 wire are canonical nonnegative
    // integers. Validate the original lexeme before JSON.parse can round it.
    if(token[0][0]!=='"'){
      if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
      continue;
    }
    property.lastIndex=token.index+token[0].length;
    if(property.test(raw)){const name:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(name))throw invalid();set.add(name);}
  }
  return JSON.parse(raw);
}
export function parseDraftDocument(raw:string){return customPublicPageDocument.parse(parseExactPageJson(raw));}
export function boundedDraftBody(expectedRevision:number,document:unknown){
  const body=JSON.stringify({...customPublicPageDocument.parse(document),expectedRevision});
  if(new TextEncoder().encode(body).byteLength>MAX_INPUT)throw invalid();return body;
}
export async function readPrivatePageJson(reply:Response,status:number[],json=true){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(!status.includes(reply.status)||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||(coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,5})$/.test(length)||Number(length)>MAX_REPLY))||
    (json&&!/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime))){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();
  if(!reader){if(json||length!==null&&Number(length)!==0)throw invalid();return null;}
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_REPLY)throw invalid();if(json)text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return json?parseExactPageJson(text+decoder.decode(),MAX_REPLY):null;
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
