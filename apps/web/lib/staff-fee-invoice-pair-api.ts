import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {sessionToken} from './auth';
import {membershipSchema} from './contracts';
import {FEES_READ} from './fee-plan-contracts';
import {FEES_ISSUE} from './fee-invoice-contracts';
import {readPrivatePageJson} from './custom-page-private-wire';
import {invoicePair,invoicePairLocator,invoicePairPath,type InvoicePair,type InvoicePairObservation} from './staff-fee-invoice-pair-contracts';

const memberSchema=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
async function pairMember(token:string,school:string){
  if(token!==await sessionToken())return null;
  const rows=z.array(memberSchema).max(400).parse(await readPrivatePageJson(await response('/api/v1/me/schools',token),[200]));
  if(new Set(rows.map(r=>r.id.toLowerCase())).size!==rows.length)return null;
  const found=rows.find(r=>r.id===school);
  return found&&new Set(found.permissions).size===found.permissions.length&&[FEES_READ,FEES_ISSUE].every(p=>found.permissions.includes(p))&&
    token===await sessionToken()?found:null;
}
const cacheDirectives=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
async function exactEmpty404(reply:Response){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),length=h.get('content-length'),
    age=h.get('age'),encoding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==404||reply.redirected||h.has('content-range')||!cache.includes('no-store')||new Set(cache).size!==cache.length||
      !cache.every(v=>cacheDirectives.has(v))||(length!==null&&length!=='0')||(age!==null&&age!=='0')||
      (encoding!==undefined&&encoding!=='identity')){
    void reply.body?.cancel().catch(()=>{});return false;
  }
  const reader=reply.body?.getReader();if(!reader)return true;
  try{
    // A marked absence is accepted only with an actually empty body.
    for(let i=0;i<8;i++){const part=await reader.read();if(part.done)return true;if(part.value.byteLength!==0)return false;}
    return false;
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function observeInvoicePair(token:string,raw:InvoicePair):Promise<InvoicePairObservation>{
  const pair=invoicePair.parse(raw),before=await pairMember(token,pair.schoolId);
  if(!before)return {kind:'unavailable'};
  const origin=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
  if(!['http:','https:'].includes(origin.protocol))return {kind:'unavailable'};
  // The existing response() throws on 404. Preserve this one native marked
  // empty response without generalizing absence for any other route.
  const reply=await fetch(new URL(invoicePairPath(pair),origin.origin),{method:'GET',
    headers:{Accept:'application/json',Authorization:'Bearer '+token},redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
  if(reply.headers.get('X-Eduverse-Fee-Invoice-Pair-Scope')!=='current-v1'){
    void reply.body?.cancel().catch(()=>{});return {kind:'unavailable'};
  }
  let outcome:InvoicePairObservation;
  if(reply.status===200){
    const locator=invoicePairLocator.parse(await readPrivatePageJson(reply,[200]));
    if(locator.schoolId!==pair.schoolId||locator.planId!==pair.planId||locator.studentId!==pair.studentId)return {kind:'unavailable'};
    outcome={kind:'found',invoiceId:locator.invoiceId};
  }else if(await exactEmpty404(reply))outcome={kind:'absent'};
  else return {kind:'unavailable'};
  const after=await pairMember(token,pair.schoolId);
  return after&&after.id===before.id&&after.slug===before.slug&&after.displayName===before.displayName?outcome:{kind:'unavailable'};
}
