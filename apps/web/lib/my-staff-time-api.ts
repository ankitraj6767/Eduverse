import 'server-only';

import {ApiError,response} from './api';
import {staffTimeAttempt,staffTimeCapability,staffTimeDate,staffTimeReceipt,staffTimeReceiptMatches,staffTimeRecord,staffTimeRecordedDates,
  staffTimeSchool,type StaffTimeAttempt} from './my-staff-time-contracts';

const root=(school:string)=>'/api/v1/schools/'+staffTimeSchool.parse(school)+'/my-staff-time';
export async function ownStaffTimeCapability(token:string,school:string) {
  return staffTimeCapability.parse(await(await response(root(school)+'/capabilities',token)).json());
}
const dayPath=(school:string,day:string)=>root(school)+'/days/'+staffTimeDate.parse(day);

export async function ownStaffTimeDay(token:string,school:string,day:string) {
  try {
    const result=staffTimeRecord.parse(await(await response(dayPath(school,day),token)).json());
    if(result.day!==day)throw Error('Unexpected own time date.');
    return result;
  } catch(cause) {
    if(cause instanceof ApiError&&cause.status===404)return null;
    throw cause;
  }
}
class IncompleteOwnRecordedTime extends Error {
  constructor() {super('Incomplete own recorded time response');}
}

export function ownRecordedTimeUnavailable(cause:unknown){
  return cause instanceof IncompleteOwnRecordedTime||
    (cause instanceof ApiError&&[409,429,502,503,504].includes(cause.status));
}

function recordedTimeWire(raw:string):unknown {
  const keys=new Set<string>();
  let depth=0,previous='';
  for(const [token] of raw.matchAll(/"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:]/g)){
    if(token==='{'||token==='['){if(++depth>2)throw new IncompleteOwnRecordedTime();}
    else if(token==='}'||token===']'){if(--depth<0)throw new IncompleteOwnRecordedTime();}
    else if(token===':'){
      if(depth!==1||!previous.startsWith('"'))throw new IncompleteOwnRecordedTime();
      const key=JSON.parse(previous) as string;
      if(keys.has(key))throw new IncompleteOwnRecordedTime();
      keys.add(key);
    }
    previous=token;
  }
  return JSON.parse(raw) as unknown;
}

async function readOwnRecordedTime(token:string,path:string):Promise<unknown>{
  const result=await response(path,token).catch((cause:unknown)=>{
    if(cause instanceof TypeError||(cause instanceof DOMException&&['AbortError','TimeoutError'].includes(cause.name)))
      throw new IncompleteOwnRecordedTime();
    throw cause;
  });
  const media=result.headers.get('content-type')?.trim();
  const cache=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase());
  const privateDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
  if(result.status!==200||result.headers.has('content-range')||
     !cache?.includes('no-store')||!cache.every(value=>privateDirectives.has(value))||
     !media||!/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteOwnRecordedTime();
  }
  const reader=result.body?.getReader();
  if(!reader)throw new IncompleteOwnRecordedTime();
  try{
    let size=0,raw='';
    const decoder=new TextDecoder('utf-8',{fatal:true});
    for(;;){
      const chunk=await reader.read();
      if(chunk.done)break;
      size+=chunk.value.byteLength;
      if(size>1024)throw new IncompleteOwnRecordedTime();
      raw+=decoder.decode(chunk.value,{stream:true});
    }
    return recordedTimeWire(raw+decoder.decode());
  }catch{
    throw new IncompleteOwnRecordedTime();
  }finally{
    void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}

export async function ownRecordedStaffTime(token:string,school:string,day?:string){
  const capPath=root(school)+'/capabilities';
  const capability=staffTimeCapability.safeParse(await readOwnRecordedTime(token,capPath));
  if(!capability.success)throw new IncompleteOwnRecordedTime();
  const listing=staffTimeRecordedDates.safeParse(await readOwnRecordedTime(token,root(school)+'/recorded-days'));
  if(!listing.success||listing.data.schoolToday!==capability.data.schoolToday||
     (day!==undefined&&!listing.data.days.includes(day)))throw new IncompleteOwnRecordedTime();
  let record:null|ReturnType<typeof staffTimeRecord.parse>=null;
  if(day!==undefined){
    const exact=staffTimeRecord.safeParse(await readOwnRecordedTime(token,dayPath(school,day)));
    if(!exact.success||exact.data.day!==day)throw new IncompleteOwnRecordedTime();
    record=exact.data;
  }
  const fresh=staffTimeCapability.safeParse(await readOwnRecordedTime(token,capPath));
  if(!fresh.success||fresh.data.schoolToday!==capability.data.schoolToday||fresh.data.timezone!==capability.data.timezone)
    throw new IncompleteOwnRecordedTime();
  return {days:listing.data.days,record};
}

export async function recordOwnStaffTime(token:string,exact:StaffTimeAttempt) {
  const attempt=staffTimeAttempt.parse(exact);
  const action=attempt.action==='CHECK_IN'?'check-in':'check-out';
  const res=await response(dayPath(attempt.school,attempt.day)+'/'+action,token,{operationId:attempt.operationId},'PUT');
  if(res.status!==200&&res.status!==201)throw Error('Unexpected own time receipt status.');
  const receipt=staffTimeReceipt.parse(await res.json());
  if(!staffTimeReceiptMatches(attempt,receipt))throw Error('Unexpected own time receipt.');
  return {receipt,replay:res.status===200};
}
