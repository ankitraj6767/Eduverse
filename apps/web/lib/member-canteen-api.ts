import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MEMBER_CANTEEN_PAGE,memberCanteenCaps,memberCanteenMenu,orderedCanteenPage,type CanteenRange } from './member-canteen-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school)+'/my-canteen';
export class UnverifiedPublishedMenu extends Error {
  constructor() { super('The live canteen publication could not be verified'); }
}
async function publication<T>(res:Response, maxBytes:number, decode:(raw:unknown)=>T):Promise<T> {
  const reader=res.body?.getReader();
  if(!reader)throw new UnverifiedPublishedMenu();
  try {
    if(res.status!==200||res.headers.has('content-range')||
      res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json'||
      !res.headers.get('cache-control')?.split(',').some(flag=>flag.trim().toLowerCase()==='no-store'))throw new UnverifiedPublishedMenu();
    const text=new TextDecoder('utf-8',{fatal:true});
    let bytes=0,body='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      bytes+=value.byteLength;
      if(bytes>maxBytes)throw new UnverifiedPublishedMenu();
      body+=text.decode(value,{stream:true});
    }
    return decode(JSON.parse(body+text.decode()) as unknown);
  } catch {
    throw new UnverifiedPublishedMenu();
  } finally {
    await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}
export async function getMemberCanteenCaps(token:string,school:string){
  return memberCanteenCaps.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function getPublishedCanteenMenus(token:string,school:string,range:CanteenRange,after?:string){
  const query=new URLSearchParams({from:range.from,to:range.to,limit:String(MEMBER_CANTEEN_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  return publication(await response(base(school)+'/menus?'+query,token),262_144,(raw)=>{
    const rows=z.array(memberCanteenMenu).max(MEMBER_CANTEEN_PAGE+1).parse(raw);
    if(!orderedCanteenPage(rows,range,after))throw new UnverifiedPublishedMenu();
    return rows;
  });
}
export async function getPublishedCanteenMenu(token:string,school:string,menu:string,expectedDay:string){
  return publication(await response(base(school)+'/menus/'+z.uuid().parse(menu),token),16_384,(raw)=>{
    const row=memberCanteenMenu.parse(raw);
    if(row.id!==menu||row.servingOn!==expectedDay)throw new UnverifiedPublishedMenu();
    return row;
  });
}
