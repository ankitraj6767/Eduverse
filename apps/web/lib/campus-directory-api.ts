import 'server-only';
import {response} from './api';
import {CAMPUS_PAGE_SIZE,campusCapabilities,campusCreateInput,campusId,campusReceipt,campusRow,checkedCampusUpdate,
  parseCampusPage,type CampusRow} from './campus-directory-contracts';

const base=(school:string)=>'/api/v1/schools/'+campusId.parse(school)+'/campuses';
const exact=(school:string,id:string)=>base(school)+'/'+campusId.parse(id);
function requireCampusWire(status:number,result:Response){
  if(result.status!==status||!result.headers.get('cache-control')?.split(',').some(token=>token.trim().toLowerCase()==='no-store'))
    throw Error('Campus directory confirmation unavailable');
}
async function wire(status:number,...args:Parameters<typeof response>){
  const result=await response(...args);
  requireCampusWire(status,result);
  return result.json() as Promise<unknown>;
}
export class IncompleteCampusPage extends Error {
  constructor(){super('Incomplete campus directory page');}
}
export async function getCampusDirectoryCapabilities(token:string,school:string,strict=false){
  if(strict)return campusCapabilities.parse(await strictCampusObservationWire(await response(base(school)+'/capabilities',token)));
  return campusCapabilities.parse(await wire(200,base(school)+'/capabilities',token));
}
export async function listSchoolCampuses(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(CAMPUS_PAGE_SIZE+1)});
  if(after!==undefined)query.set('after',campusId.parse(after));
  const result=await response(base(school)+'?'+query,token);
  requireCampusWire(200,result);
  if(result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteCampusPage();
  }
  return parseCampusPage(await result.json(),after);
}
export async function getSchoolCampus(token:string,school:string,id:string){
  const row=campusRow.parse(await wire(200,exact(school,id),token));
  if(row.id!==id)throw Error('Campus directory response did not match the exact selection');
  return row;
}
export async function createSchoolCampus(token:string,school:string,input:unknown){
  const result=await response(base(school),token,campusCreateInput.parse(input),'POST');
  requireCampusWire(201,result);
  if(result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw Error('Incomplete campus directory creation confirmation');
  }
  const receipt=campusReceipt.parse(await result.json());
  if(receipt.revision!==0)throw Error('Campus directory creation not confirmed');
  return receipt;
}
export async function renameSchoolCampus(token:string,school:string,prior:CampusRow,label:string){
  const receipt=campusReceipt.parse(await wire(200,exact(school,prior.id)+'/label',token,
    {label,expectedRevision:prior.revision},'PUT'));
  return {receipt,unchanged:checkedCampusUpdate(receipt,prior,label)};
}
export async function retireSchoolCampus(token:string,school:string,prior:CampusRow){
  const receipt=campusReceipt.parse(await wire(200,exact(school,prior.id)+'/retirement',token,
    {expectedRevision:prior.revision},'PUT'));
  checkedCampusUpdate(receipt,prior);
  return receipt;
}

const privateDirectives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const observationInvalid=()=>Error('Exact campus observation unavailable');
async function strictCampusObservationWire(result:Response){
  const h=result.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    media=h.get('content-type')??'',length=h.get('content-length'),encoding=h.get('content-encoding')?.trim().toLowerCase(),age=h.get('age');
  if(result.status!==200||result.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>privateDirectives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
    (encoding!==undefined&&!['identity','gzip','br','deflate'].includes(encoding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,3})$/.test(length)||Number(length)>1024))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)){
    void result.body?.cancel().catch(()=>{});throw observationInvalid();
  }
  const reader=result.body?.getReader();if(!reader)throw observationInvalid();
  try{
    let size=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>1024)throw observationInvalid();raw+=decoder.decode(value,{stream:true});}
    if((!encoding||encoding==='identity')&&length!==null&&Number(length)!==size)throw observationInvalid();
    raw+=decoder.decode();
    const pair=/"([A-Za-z]+)"[ \t\r\n]*:[ \t\r\n]*(?:"[0-9a-f-]+"|true|false|0)/g;
    const keys=[...raw.matchAll(pair)].map(m=>m[1]);
    // These native observations contain exactly two flat fields; reject duplicate or escaped keys,
    // fractional/alternate revision representations and any non-JSON framing before Zod.
    if(keys.length!==2||new Set(keys).size!==2||!/^\s*\{\s*X\s*,\s*X\s*\}\s*$/.test(raw.replace(pair,'X'))||
      /[^\x20\t\r\n\x21-\x7e]/.test(raw))throw observationInvalid();
    return JSON.parse(raw) as unknown;
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
/** Native POST is an exact read-only observation, not a repeated create or causal receipt. */
export async function observeInitialSchoolCampus(token:string,school:string,input:unknown){
  const result=await response(base(school)+'/creation/observation',token,campusCreateInput.parse(input),'POST');
  const receipt=campusReceipt.parse(await strictCampusObservationWire(result));
  if(receipt.revision!==0)throw observationInvalid();
  return receipt;
}
