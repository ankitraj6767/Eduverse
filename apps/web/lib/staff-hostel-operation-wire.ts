const size=256;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
type Receipt={id:string;attendanceDay:string};

export async function verifiedHostelOperationWire(response:Response,expectedDay:string,write:boolean):Promise<Receipt|null>{
  const cache=(response.headers.get('cache-control')??'').toLowerCase().split(',').map(value=>value.trim());
  const mime=(response.headers.get('content-type')??'').trim();
  const length=response.headers.get('content-length');
  if((response.status!==200&&(!write||response.status!==201))||response.headers.has('content-range')||
    !cache.includes('no-store')||cache.some(part=>/^public(?:\s*=|$)/.test(part))||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)||
    (length!==null&&(!/^[0-9]{1,3}$/.test(length)||Number(length)>size))||!response.body){
    void response.body?.cancel().catch(()=>{});
    return null;
  }
  const reader=response.body.getReader(),bytes=new Uint8Array(size);
  let offset=0;
  try{
    while(true){
      const chunk=await reader.read();
      if(chunk.done)break;
      if(chunk.value.length>size-offset){void reader.cancel().catch(()=>{});return null;}
      bytes.set(chunk.value,offset);
      offset+=chunk.value.length;
    }
    if(length!==null&&!response.headers.has('content-encoding')&&offset!==Number(length))return null;
    const wire=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const fields=/^[ \t\r\n]*\{([^{}]*)\}[ \t\r\n]*$/.exec(wire)?.[1].split(',');
    if(fields?.length!==2)return null;
    const exact=new Map<string,string>();
    for(const field of fields){
      const entry=/^[ \t\r\n]*"(id|attendanceDay)"[ \t\r\n]*:[ \t\r\n]*"([0-9a-f-]+)"[ \t\r\n]*$/.exec(field);
      if(!entry||exact.has(entry[1]))return null;
      exact.set(entry[1],entry[2]);
    }
    const id=exact.get('id'),attendanceDay=exact.get('attendanceDay');
    return id&&uuid.test(id)&&id!=='00000000-0000-0000-0000-000000000000'&&attendanceDay===expectedDay
      ?{id,attendanceDay}:null;
  }catch{return null;}
  finally{reader.releaseLock();}
}
