'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { getMyStaffLeaveCapability, listMyStaffLeaveCategories, submitMyStaffLeaveReview } from '../../../../lib/my-staff-leave-api';
import {
  confirmMyStaffLeaveInput, MY_STAFF_LEAVE_PAGE, myStaffLeaveUrl, prepareMyStaffLeaveInput,
} from '../../../../lib/my-staff-leave-contracts';
import { openMyStaffLeave, sealMyStaffLeave } from '../../../../lib/my-staff-leave-ticket';

type Failure = { kind: 'error' | 'denied'; message: string };
export type StaffLeavePrepared = Failure | { kind: 'ready'; selection: string; category: string; categoryCode: string; startsOn: string; endsOn: string };
export type StaffLeaveOutcome = Failure | { kind: 'uncertain'; message: string } | { kind: 'success'; message: string; url: string };
const denied = (message: string): Failure => ({ kind: 'denied', message });
const failure = (message: string): Failure => ({ kind: 'error', message });
const expired = () => denied('This review is no longer available. Check your leave requests before starting another.');
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();
async function verifiedCapability(token: string, school: string) {
  if (!(await memberships(token)).some(({ id }) => id === school)) return null;
  const capability = await getMyStaffLeaveCapability(token, school);
  return capability.canRequest ? capability : null;
}
function deniedAccess(cause: unknown) {
  if (!(cause instanceof ApiError)) return null;
  if (cause.status === 401) return denied('Sign in again before continuing.');
  if ([403, 404].includes(cause.status)) return denied('This request or category is not available in your school workspace.');
  return null;
}
export async function prepareMyStaffLeave(untrusted: unknown): Promise<StaffLeavePrepared> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const input = prepareMyStaffLeaveInput.safeParse(untrusted);
  if (!input.success) return failure('Choose a start and end date for 1 to 30 consecutive school-local calendar days.');
  const { school, selection, startsOn, endsOn } = input.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  const chosen = await openMyStaffLeave(key(), selection, token, school);
  if (chosen?.kind !== 'category') return expired();
  try {
    const capability = await verifiedCapability(token, school);
    if (!capability) return denied('Staff leave requests are unavailable in this school workspace.');
    if (startsOn < capability.schoolToday) return failure('Start on or after the school’s current date: ' + capability.schoolToday + '.');
    const category = (await listMyStaffLeaveCategories(token, school, chosen.after)).slice(0, MY_STAFF_LEAVE_PAGE)
      .find(({ id }) => id === chosen.category);
    if (!category) return denied('That category is no longer available. Choose a current category.');
    if (!await verifiedCapability(token, school) || await sessionToken() !== token)
      return denied('Staff leave requests are unavailable in this school workspace.');
    return { kind: 'ready', category: category.label, categoryCode: category.code, startsOn, endsOn, selection: await sealMyStaffLeave(key(), token, school,
      { kind: 'submit-review', category: category.id, operation: randomUUID(), startsOn, endsOn }) };
  } catch (cause) {
    return deniedAccess(cause) ?? failure('We could not prepare a review. No request was submitted. Try again.');
  }
}
export async function confirmMyStaffLeave(untrusted: unknown): Promise<StaffLeaveOutcome> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const input = confirmMyStaffLeaveInput.safeParse(untrusted);
  if (!input.success) return denied('Review and explicitly confirm this change first.');
  const { school, selection } = input.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  const review = await openMyStaffLeave(key(), selection, token, school);
  if (!(review?.kind === 'submit-review' || review?.kind === 'withdraw-review')) return expired();
  let mayHaveAttempted = false;
  try {
    if (!await verifiedCapability(token, school)) return denied('Staff leave requests are unavailable in this school workspace.');
    // Do not pre-filter by today's date or category on replay; the API checks the same operation before its current date gate.
    mayHaveAttempted = true;
    const item = await submitMyStaffLeaveReview(token, school, review);
    const url = myStaffLeaveUrl(school, await sealMyStaffLeave(key(), token, school, { kind: 'detail', leave: item.id }));
    return { kind: 'success', url, message: review.kind === 'submit-review' ? 'Leave request recorded. Check its current status.' : 'Leave request withdrawn.' };
  } catch (cause) {
    const access = deniedAccess(cause);
    if (access) return access;
    if (cause instanceof ApiError) {
      if (cause.status === 409) return denied(review.kind === 'withdraw-review'
        ? 'The leave request changed before withdrawal. Reopen it to check its latest status.'
        : 'The school could not accept these dates. Check for overlapping pending or approved requests before trying again.');
      if (cause.status === 400) return denied('The school rejected the reviewed dates or state. Reopen staff leave to see current options.');
    }
    if (review.kind === 'withdraw-review' && mayHaveAttempted) return {
      kind: 'uncertain', message: 'We could not verify the withdrawal. Check the current request without resending.',
    };
    return failure('We could not verify the result. Retry this same review or check your leave requests. Do not submit a duplicate.');
  }
}
