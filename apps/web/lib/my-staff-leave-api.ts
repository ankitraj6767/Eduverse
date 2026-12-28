import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {sessionToken} from './auth';
import {membershipSchema} from './contracts';
import {readPrivatePageJson} from './custom-page-private-wire';
import { hasBareNoStore } from './private-response-cache';
import {
  MY_STAFF_LEAVE_PAGE, matchesMyStaffLeaveReview, myStaffLeaveCapability, myStaffLeaveCategory,
  myStaffLeaveRecord, recordedOwnStaffLeave, orderedStaffLeavePage, type MyStaffLeaveReview,
} from './my-staff-leave-contracts';

const schoolPath = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const root = (school: string) => schoolPath(school) + '/my-staff-leave';
const exact = (school: string, leave: string) => root(school) + '/requests/' + z.uuid().parse(leave);

export async function getMyStaffLeaveCapability(token: string, school: string) {
  return myStaffLeaveCapability.parse(await (await response(schoolPath(school) + '/staff-leave/capabilities', token)).json());
}
function page(path: string, after?: string) {
  return path + '?' + new URLSearchParams({
    limit: String(MY_STAFF_LEAVE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}),
  });
}
export async function listMyStaffLeaveCategories(token: string, school: string, after?: string) {
  const rows = z.array(myStaffLeaveCategory).max(MY_STAFF_LEAVE_PAGE + 1)
    .parse(await (await response(page(root(school) + '/categories', after), token)).json());
  if (!orderedStaffLeavePage(rows, after)) throw new Error('Unexpected leave category page');
  return rows;
}
export async function listMyStaffLeave(token: string, school: string, after?: string) {
  const rows = z.array(myStaffLeaveRecord).max(MY_STAFF_LEAVE_PAGE + 1)
    .parse(await (await response(page(root(school) + '/requests', after), token)).json());
  if (!orderedStaffLeavePage(rows, after)) throw new Error('Unexpected private leave page');
  return rows;
}
class IncompletePrivateLeave extends Error {}
async function completePrivateLeave(result: Response, statuses: readonly number[]) {
  const media = result.headers.get('content-type');
  if (!statuses.includes(result.status) || result.headers.has('content-range') || !media || media.includes(',') ||
      media.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json' ||
      !hasBareNoStore(result.headers.get('cache-control'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompletePrivateLeave('Incomplete private leave request');
  }
  return myStaffLeaveRecord.parse(await result.json());
}
export async function readMyStaffLeave(token: string, school: string, leave: string) {
  const result = await response(exact(school, leave), token);
  const item = await completePrivateLeave(result, [200]);
  if (item.id !== leave) throw new IncompletePrivateLeave('Unexpected private leave request');
  return item;
}
export async function checkMyStaffLeaveDetail(token: string, school: string, leave: string) {
  try { return await readMyStaffLeave(token, school, leave); }
  catch (cause) {
    if (cause instanceof IncompletePrivateLeave || cause instanceof SyntaxError || cause instanceof z.ZodError ||
      cause instanceof TypeError || (cause instanceof DOMException && cause.name === 'TimeoutError') ||
      (cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status))) return null;
    throw cause;
  }
}
export async function readKnownOwnLeave(token:string,school:string,leave:string) {
  try { return await readMyStaffLeave(token, school, leave); }
  catch (cause) {
    if (cause instanceof IncompletePrivateLeave || cause instanceof SyntaxError || cause instanceof z.ZodError ||
      cause instanceof TypeError || (cause instanceof DOMException && cause.name === 'TimeoutError') ||
      (cause instanceof ApiError && [404, 429, 502, 503, 504].includes(cause.status))) return null;
    throw cause;
  }
}
const observationMembership=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
async function currentObservationMember(token:string,school:string){
  if(token!==await sessionToken())return null;
  const rows=z.array(observationMembership).max(400).parse(await readPrivatePageJson(await response('/api/v1/me/schools',token),[200]));
  if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length)return null;
  const row=rows.find(r=>r.id===school);
  return row&&new Set(row.permissions).size===row.permissions.length&&row.permissions.includes('leave.request')&&
    token===await sessionToken()?row:null;
}
export class ObservationAccessDenied extends Error {}
async function currentObservationAuthority(token:string,school:string){
  const member=await currentObservationMember(token,school);
  if(!member||!myStaffLeaveCapability.strict().parse(await readPrivatePageJson(
    await response(schoolPath(school)+'/staff-leave/capabilities',token),[200])).canRequest||token!==await sessionToken())
    throw new ObservationAccessDenied();
  return member;
}
async function exactEmptyPrivate404(reply:Response){
  const cache=(reply.headers.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase());
  const allowed=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
  try{
    if(reply.status!==404||reply.redirected||reply.headers.has('content-range')||
      !cache.includes('no-store')||!cache.every(v=>allowed.has(v))||new Set(cache).size!==cache.length||
      (reply.headers.has('age')&&reply.headers.get('age')!=='0')||
      (reply.headers.has('content-length')&&reply.headers.get('content-length')!=='0')||
      (reply.headers.has('content-encoding')&&reply.headers.get('content-encoding')!=='identity'))return false;
    if(!reply.body)return true;
    const reader=reply.body.getReader();
    try{const {done}=await reader.read();return done;}
    finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
  }finally{if(!reply.body?.locked)void reply.body?.cancel().catch(()=>{});}
}
export async function observeRecordedMyStaffLeave(token:string,school:string,review:Extract<MyStaffLeaveReview,{kind:'submit-review'}>){
  const before=await currentObservationAuthority(token,school);
  let item:null|z.output<typeof recordedOwnStaffLeave>=null;
  try{
    // Keep this raw-response adapter local to the read-only point; the generic
    // response helper throws before an empty 404 can be verified.
    const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
    if(!['http:','https:'].includes(base.protocol))throw new Error('Invalid API origin');
    const reply=await fetch(new URL(root(school)+'/requests/recorded-observation',base.origin),{
      method:'POST',cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8_000),
      headers:{Accept:'application/json',Authorization:'Bearer '+token,'Content-Type':'application/json'},
      body:JSON.stringify({startsOn:review.startsOn,endsOn:review.endsOn,categoryId:review.category,operationId:review.operation}),
    });
    if(reply.status===401||reply.status===403){
      void reply.body?.cancel().catch(()=>{});throw new ObservationAccessDenied();
    }
    if(reply.status===404){if(!await exactEmptyPrivate404(reply))throw new Error('Incomplete private observation');}
    else{
      const parsed=recordedOwnStaffLeave.parse(await readPrivatePageJson(reply,[200]));
      if(matchesMyStaffLeaveReview(parsed,review))item=parsed;
    }
  }catch(cause){if(cause instanceof ObservationAccessDenied)throw cause;}
  const after=await currentObservationAuthority(token,school);
  if(before.id!==after.id||before.slug!==after.slug||before.displayName!==after.displayName)throw new ObservationAccessDenied();
  return item;
}
export async function submitMyStaffLeaveReview(token: string, school: string, review: MyStaffLeaveReview) {
  if (review.kind === 'submit-review') {
    const receipt = await response(root(school) + '/requests', token,
      { startsOn: review.startsOn, endsOn: review.endsOn, categoryId: review.category, operationId: review.operation }, 'POST');
    const item = await completePrivateLeave(receipt, [200, 201]);
    if (!matchesMyStaffLeaveReview(item, review) || (receipt.status === 201 && (item.state !== 'PENDING' || item.revision !== 0)))
      throw new Error('Unexpected private leave acknowledgment');
    return item;
  }
  try {
    const receipt = await response(exact(school, review.leave) + '/withdrawal', token, { expectedRevision: review.revision }, 'PUT');
    const item = await completePrivateLeave(receipt, [200]);
    if (!matchesMyStaffLeaveReview(item, review)) throw new Error('Unexpected withdrawal acknowledgment');
    return item;
  } catch (cause) {
    if (cause instanceof ApiError && [400, 401, 403, 404].includes(cause.status)) throw cause;
    // The exact authorized current record can reconcile a lost withdrawal confirmation; never resubmit against a newer revision.
    try {
      const item = await readMyStaffLeave(token, school, review.leave);
      if (matchesMyStaffLeaveReview(item, review)) return item;
    } catch (readFailure) {
      // An unavailable recheck cannot turn an explicit stale write rejection into an unknown write.
      if (!(cause instanceof ApiError && cause.status === 409) ||
        (readFailure instanceof ApiError && [401, 403, 404].includes(readFailure.status))) throw readFailure;
    }
    throw cause;
  }
}
