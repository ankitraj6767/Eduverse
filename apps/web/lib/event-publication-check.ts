const rawUuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

export function eventUuidPredecessor(value:string):string|null {
  if(!rawUuid.test(value))return null;
  const raw=BigInt('0x'+value.replaceAll('-',''));
  if(raw===0n)return null;
  const hex=(raw-1n).toString(16).padStart(32,'0');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}

export function eventPublicationRevision(value:unknown):number|null {
  if(typeof value!=='string'||!/^[1-9][0-9]{0,15}$/.test(value))return null;
  const count=Number(value);
  return Number.isSafeInteger(count)?count:null;
}

type Publication={id:string;kind:'CLOSURE'|'EVENT';state:'DRAFT'|'PUBLISHED'|'CANCELLED';startsOn:string;revision:number};

export function matchPublishedEvent<T extends Publication>(rows:T[],expected:{event:string;on:string;revision:number}){
  const row=rows.length===1?rows[0]:undefined;
  if(!row||row.id!==expected.event||row.startsOn!==expected.on||row.kind!=='EVENT')return {kind:'absent'} as const;
  if(row.state!=='PUBLISHED'||row.revision!==expected.revision)return {kind:'changed'} as const;
  return {kind:'published',event:row} as const;
}

export class UnverifiedEventPublication extends Error {
  constructor(){super('The exact calendar publication could not be verified');}
}
export async function readEventPublication<T>(res:Response,decode:(raw:unknown)=>T):Promise<T>{
  const reader=res.body?.getReader();
  if(!reader)throw new UnverifiedEventPublication();
  try{
    if(res.status!==200||res.headers.has('content-range')||
      res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json')throw new UnverifiedEventPublication();
    const utf8=new TextDecoder('utf-8',{fatal:true});
    let size=0,body='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>8192)throw new UnverifiedEventPublication();
      body+=utf8.decode(value,{stream:true});
    }
    return decode(JSON.parse(body+utf8.decode()) as unknown);
  }catch{throw new UnverifiedEventPublication();}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
