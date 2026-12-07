type OwnBooking={id:string;active:boolean};
export class UnverifiedConferenceReservation extends Error {
  constructor(){super('The exact active reservation could not be verified');}
}
export function ownConferenceReservationQuery(booking:string) {
  if(!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(booking))throw new UnverifiedConferenceReservation();
  const exact=BigInt('0x'+booking.replaceAll('-',''));
  const query=new URLSearchParams({limit:'1'});
  if(exact>0n){
    const hex=(exact-1n).toString(16).padStart(32,'0');
    query.set('after',[hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-'));
  }
  return query;
}
export function ownActiveConferenceReservation<T extends OwnBooking>(booking:string,rows:T[]) {
  return rows.length===1&&rows[0].id===booking&&rows[0].active?rows[0]:null;
}
export async function readConferenceReservationBody<T>(res:Response,decode:(raw:unknown)=>T,maxBytes=8192):Promise<T>{
  const reader=res.body?.getReader();
  if(!reader)throw new UnverifiedConferenceReservation();
  try{
    if(res.status!==200||res.headers.has('content-range')||
      res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json')throw new UnverifiedConferenceReservation();
    const utf8=new TextDecoder('utf-8',{fatal:true});
    let size=0,body='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>maxBytes)throw new UnverifiedConferenceReservation();
      body+=utf8.decode(value,{stream:true});
    }
    return decode(JSON.parse(body+utf8.decode()) as unknown);
  }catch{throw new UnverifiedConferenceReservation();}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
