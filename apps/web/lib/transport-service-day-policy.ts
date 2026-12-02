type Direction='PICKUP'|'DROP_OFF';
export class UnverifiedServiceDay extends Error {
  constructor(){super('The exact route service day could not be verified');}
}

export function permitsRouteDayHandoff(scope:'ordinary'|'assigned',assignedTrip:boolean,manageTrips:boolean) {
  // A deliberately narrow assigned-route view never leads into the broader
  // native trip audience selected for a user who has a trip-management grant.
  return scope==='assigned' ? assignedTrip&&!manageTrips : assignedTrip||manageTrips;
}

type RouteRevision={id:string;state:'DRAFT'|'PUBLISHED'|'ARCHIVED';revision:number};
export function samePublishedRoute(before:RouteRevision,after:RouteRevision) {
  return before.state==='PUBLISHED'&&after.state==='PUBLISHED'&&before.id===after.id&&before.revision===after.revision;
}

export function serviceDayRecords<T extends {id:string;serviceOn:string;direction:Direction}>(records:T[],day:string) {
  if(records.length>2||records.some(row=>row.serviceOn!==day)||
    new Set(records.map(r=>r.id)).size!==records.length||
    new Set(records.map(r=>r.direction)).size!==records.length)throw new UnverifiedServiceDay();
  return {pickup:records.find(row=>row.direction==='PICKUP')??null,
    dropOff:records.find(row=>row.direction==='DROP_OFF')??null};
}

export async function readServiceDayBody<T>(res:Response,decode:(raw:unknown)=>T):Promise<T>{
  const reader=res.body?.getReader();
  if(!reader)throw new UnverifiedServiceDay();
  try{
    if(res.status!==200||res.headers.has('content-range')||
      res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json')throw new UnverifiedServiceDay();
    const utf8=new TextDecoder('utf-8',{fatal:true});
    let size=0,body='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>8192)throw new UnverifiedServiceDay();
      body+=utf8.decode(value,{stream:true});
    }
    return decode(JSON.parse(body+utf8.decode()) as unknown);
  }catch{throw new UnverifiedServiceDay();}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
