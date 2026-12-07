import {schoolIdSchema} from './contracts.ts';
import {operationsDay} from './school-operations-contracts.ts';

export const OPERATIONS_CSV_TYPE='text/csv';
export const OPERATIONS_CSV_NAME='eduverse-operations-summary.csv';
export const OPERATIONS_CSV_INTENT='x-eduverse-operations-download';
export const OPERATIONS_CSV_MAX_BYTES=2048;
const header='date_basis,school_local_date,section,indicator,count';
const groups=[
  ['learners','rostered','placed_today'],
  ['attendance','marked','present','late','absent','excused'],
  ['admissions','cases'],
  ['library_inventory','published_titles','physical_copies'],
  ['circulation','open_loans','overdue_today'],
  ['transport','published_routes'],
  ['hostel','active_beds'],
] as const;

export function operationsCsvPath(school:string,day:string){
  return '/workspace/'+schoolIdSchema.parse(school)+'/operations/overview.csv?'+new URLSearchParams({day:operationsDay.parse(day)});
}
export function operationsCsvDay(search:URLSearchParams){
  const all=[...search];
  if(all.length!==1||all[0][0]!=='day')return null;
  const day=operationsDay.safeParse(all[0][1]);
  return day.success?day.data:null;
}
export function isOperationsCsvIntent(headers:Headers,origin:string){
  if(headers.get(OPERATIONS_CSV_INTENT)!=='1'||headers.get('accept')!==OPERATIONS_CSV_TYPE||
    headers.has('next-router-prefetch')||['purpose','sec-purpose'].some(name=>/prefetch|prerender/i.test(headers.get(name)??'')))return false;
  const site=headers.get('sec-fetch-site'),mode=headers.get('sec-fetch-mode');
  const source=headers.get('origin'),referrer=headers.get('referer');
  if((site!==null&&site!=='same-origin')||(mode!==null&&mode!=='same-origin')||(source!==null&&source!==origin))return false;
  if(referrer!==null){
    try{if(new URL(referrer).origin!==origin)return false;}catch{return false;}
  }
  return site==='same-origin'||source===origin||referrer!==null;
}

export function isOperationsCsv(bytes:Uint8Array,schoolToday:string,day:string){
  if(bytes.byteLength>OPERATIONS_CSV_MAX_BYTES||!operationsDay.safeParse(schoolToday).success||
    !operationsDay.safeParse(day).success||day>schoolToday)return false;
  let decoded:string;
  try{decoded=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes);}catch{return false;}
  const rows=decoded.split('\r\n');
  if(rows.shift()!==header||rows.pop()!=='')return false;
  let line=0;
  for(const [section,...indicators] of groups){
    const attendance=section==='attendance';
    const prefix=(attendance?'attendance_day,'+day:'current_school_day,'+schoolToday)+','+section+',';
    if(!rows[line]?.startsWith(prefix))continue;
    const values:number[]=[];
    for(const indicator of indicators){
      const first=prefix+indicator+',';
      const row=rows[line++];
      if(!row?.startsWith(first))return false;
      const value=row.slice(first.length);
      if(!/^(?:0|[1-9][0-9]{0,15})$/.test(value)||!Number.isSafeInteger(Number(value)))return false;
      values.push(Number(value));
    }
    if(section==='attendance'&&BigInt(values[0])!==values.slice(1).reduce((sum,value)=>sum+BigInt(value),0n))return false;
    if((section==='learners'||section==='circulation')&&values[1]>values[0])return false;
  }
  return line===rows.length;
}

export async function readOperationsCsv(response:Response,schoolToday:string,day:string){
  const length=response.headers.get('content-length');
  const encoding=response.headers.get('content-encoding')?.toLowerCase();
  const type=response.headers.get('content-type')??'';
  if(response.status!==200||response.headers.has('content-range')||!/^text\/csv(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(type)||!response.body||
    (length!==null&&(!/^\d{1,4}$/.test(length)||Number(length)<header.length+2||Number(length)>OPERATIONS_CSV_MAX_BYTES))){
    await response.body?.cancel().catch(()=>{});
    throw new Error('Invalid operations export response');
  }
  const bytes=new Uint8Array(OPERATIONS_CSV_MAX_BYTES);
  const reader=response.body.getReader();
  let size=0;
  try{
    for(;;){
      const next=await reader.read();
      if(next.done)break;
      if(size+next.value.byteLength>bytes.length)throw new Error('Operations CSV exceeded size limit');
      bytes.set(next.value,size);
      size+=next.value.byteLength;
    }
  }finally{
    await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
  const file=bytes.slice(0,size);
  if((length!==null&&(!encoding||encoding==='identity')&&Number(length)!==size)||!isOperationsCsv(file,schoolToday,day))
    throw new Error('Invalid operations export file');
  return file;
}
