// Exact native known homework GET and publication PUT both explicitly
// return no-store. Keep this proof separate from legacy list/create contracts.
const MAX_BYTES=32*1024;
const caches=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
const codings=new Set(['identity','gzip','deflate','br']);
const invalid=()=>Error('Unverified exact homework response');
export async function readExactHomeworkWire(reply:Response):Promise<unknown>{
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    length=h.get('content-length'),age=h.get('age'),encoding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>caches.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
    (encoding!==undefined&&!codings.has(encoding))||
    (length!==null&&(!/^(0|[1-9][0-9]{0,5})$/.test(length)||Number(length)>MAX_BYTES))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')?.trim()??'')||!reply.body){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body.getReader(),bytes=new Uint8Array(MAX_BYTES);let size=0;
  try{
    for(;;){const {done,value}=await reader.read();if(done)break;if(size+value.byteLength>MAX_BYTES)throw invalid();bytes.set(value,size);size+=value.byteLength;}
    if((!encoding||encoding==='identity')&&length!==null&&size!==Number(length))throw invalid();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,size));
    const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
      if(token[0]==='{'||token[0]==='['){if(++depth>4)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
      if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
      if(token[0][0]!=='"'){
        // Revision is the only native number; never accept JS-rounded input.
        if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
        continue;
      }
      property.lastIndex=token.index+token[0].length;
      if(property.test(raw)){const name:string=JSON.parse(token[0]),fields=objects.at(-1);if(!fields||fields.has(name))throw invalid();fields.add(name);}
    }
    return JSON.parse(raw);
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
