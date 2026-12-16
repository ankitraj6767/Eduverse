/** Private full native JSON. The limit also applies after transfer decompression. */
export async function readPrivateHostelTransferJson(reply:Response,expected:200|201,limit:number):Promise<unknown>{
  const fail=()=>new Error('Unverified hostel transfer response');
  const mime=(reply.headers.get('content-type')??'').trim();
  const cache=(reply.headers.get('cache-control')??'').toLowerCase().split(',').map(part=>part.trim());
  const length=reply.headers.get('content-length');
  const encoding=reply.headers.get('content-encoding')?.trim().toLowerCase();
  const uncompressed=!encoding||encoding==='identity';
  if(reply.status!==expected||reply.redirected||reply.headers.has('content-range')||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)||
    !cache.includes('no-store')||cache.some(part=>/^public(?:\s*=|$)/.test(part))||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>limit))||!reply.body){
    void reply.body?.cancel().catch(()=>{});
    throw fail();
  }
  const bytes=new Uint8Array(limit),reader=reply.body.getReader();
  let offset=0;
  try{
    while(true){
      const part=await reader.read();
      if(part.done)break;
      if(part.value.length>limit-offset){void reader.cancel().catch(()=>{});throw fail();}
      bytes.set(part.value,offset);
      offset+=part.value.length;
    }
    if(length!==null&&uncompressed&&offset!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed=JSON.parse(raw);
    // The JSON parser validates the grammar first. Scan full quoted tokens so escaped
    // quotes, commas and braces in labels never look like properties or structural tokens.
    const objects:Set<string>[]=[],isProperty=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      isProperty.lastIndex=token.index+token[0].length;
      if(!isProperty.test(raw))continue;
      const name:string=JSON.parse(token[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();
      fields.add(name);
    }
    return parsed;
  }finally{reader.releaseLock();}
}
