import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { hasBareNoStore } from './private-response-cache';
import {
  MY_STAFF_LEAVE_PAGE, matchesMyStaffLeaveReview, myStaffLeaveCapability, myStaffLeaveCategory,
  myStaffLeaveRecord, orderedStaffLeavePage, type MyStaffLeaveReview,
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
  try {
    const reply=await response(exact(school,leave),token);
    const mime=reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
    const cache=reply.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase());
    if(reply.status!==200||reply.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
      void reply.body?.cancel().catch(()=>{});
      return null;
    }
    const checked=myStaffLeaveRecord.safeParse(await reply.json());
    return checked.success&&checked.data.id===leave?checked.data:null;
  }catch(cause){
    if(cause instanceof ApiError&&[404,429,502,503,504].includes(cause.status)||
      cause instanceof SyntaxError||cause instanceof TypeError||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  }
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
