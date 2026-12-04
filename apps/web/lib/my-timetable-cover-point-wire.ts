/** Whole private JSON evidence only. Streaming cap also covers decoded compressed bodies. */
export function isWholePrivateCoverJson(reply:Response){
  const mime=(reply.headers.get('content-type')??'').trim();
  const cache=(reply.headers.get('cache-control')??'').toLowerCase().split(',').map((part)=>part.trim());
  return reply.status===200&&!reply.headers.has('content-range')&&
    /^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)&&
    cache.includes('no-store')&&!cache.some((part)=>/^public(?:\s*=|$)/.test(part));
}
export async function readBoundedCoverJson(reply:Response,limit:number):Promise<unknown>{
  const length=reply.headers.get('content-length');
  if(!reply.body||(length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>limit))){
    void reply.body?.cancel().catch(()=>{});
    throw new Error('Incomplete cover response');
  }
  const reader=reply.body.getReader();
  const bytes=new Uint8Array(limit);
  let offset=0;
  try{
    while(true){
      const part=await reader.read();
      if(part.done)break;
      if(part.value.length>limit-offset){
        void reader.cancel().catch(()=>{});
        throw new Error('Incomplete cover response');
      }
      bytes.set(part.value,offset);
      offset+=part.value.length;
    }
    if(length!==null&&!reply.headers.has('content-encoding')&&offset!==Number(length))
      throw new Error('Incomplete cover response');
    return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes.subarray(0,offset)));
  }finally{reader.releaseLock();}
}
export async function readWholePrivateCoverJson(reply:Response,limit=2048):Promise<unknown|null>{
  if(!isWholePrivateCoverJson(reply)){void reply.body?.cancel().catch(()=>{});return null;}
  try{return await readBoundedCoverJson(reply,limit);}catch{return null;}
}
