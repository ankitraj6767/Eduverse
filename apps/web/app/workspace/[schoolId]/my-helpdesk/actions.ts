'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { memberHelpdeskAvailable, memberHelpdeskCategories, submitHelpdeskReview } from '../../../../lib/member-helpdesk-api';
import { helpdeskConfirmation, helpdeskPrepare, helpdeskUrl, MEMBER_HELPDESK_PAGE } from '../../../../lib/member-helpdesk-contracts';
import { openHelpdesk, sealHelpdesk } from '../../../../lib/member-helpdesk-ticket';

type Failure = { kind: 'error' | 'denied'; message: string };
export type HelpdeskPrepared = Failure | { kind: 'ready'; selection: string; category: string; title: string; body: string };
export type HelpdeskOutcome = Failure | { kind: 'success'; message: string; url: string };
const denied = (message: string): Failure => ({ kind: 'denied', message });
const failure = (message: string): Failure => ({ kind: 'error', message });
const expired = () => denied('This review is no longer available. Return to the helpdesk and check your tickets before creating a new request.');
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();
async function hasAccess(token: string, school: string) {
  return (await memberships(token)).some(({ id }) => id === school) && await memberHelpdeskAvailable(token, school);
}
function deniedAccess(cause: unknown) {
  if (!(cause instanceof ApiError)) return null;
  if (cause.status === 401) return denied('Sign in again before continuing.');
  if ([403, 404].includes(cause.status)) return denied('This selection is no longer available in your school helpdesk.');
  return null;
}

export async function prepareHelpdeskTicket(untrusted: unknown): Promise<HelpdeskPrepared> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const input = helpdeskPrepare.safeParse(untrusted);
  if (!input.success) return failure('Enter a one-line subject and a description within the shown limits. Remove unsupported control characters.');
  const { school, selection, title, body } = input.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  const choose = await openHelpdesk(key(), selection, token, school);
  if (choose?.kind !== 'category') return expired();
  try {
    if (!await hasAccess(token, school)) return denied('The helpdesk is not available in this school workspace.');
    const category = (await memberHelpdeskCategories(token, school, choose.after)).slice(0, MEMBER_HELPDESK_PAGE)
      .find(({ id }) => id === choose.category);
    if (!category) return denied('That category is no longer available. Choose a current category.');
    return { kind: 'ready', category: category.label, title, body, selection: await sealHelpdesk(key(), token, school,
      { kind: 'open-review', operation: randomUUID(), category: category.id, title, body }) };
  } catch (cause) {
    return deniedAccess(cause) ?? failure('We could not prepare a review. Your ticket was not submitted. Try again.');
  }
}

export async function confirmHelpdeskTicket(untrusted: unknown): Promise<HelpdeskOutcome> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const input = helpdeskConfirmation.safeParse(untrusted);
  if (!input.success) return denied('Review and explicitly confirm this change first.');
  const { school, selection } = input.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  const review = await openHelpdesk(key(), selection, token, school);
  if (!(review?.kind === 'open-review' || review?.kind === 'cancel-review')) return expired();
  try {
    if (!await hasAccess(token, school)) return denied('The helpdesk is not available in this school workspace.');
    const item = await submitHelpdeskReview(token, school, review);
    const url = helpdeskUrl(school, await sealHelpdesk(key(), token, school, { kind: 'detail', ticket: item.id }));
    return { kind: 'success', url, message: review.kind === 'open-review' ? 'Ticket recorded.' : 'Ticket cancelled.' };
  } catch (cause) {
    const access = deniedAccess(cause);
    if (access) return access;
    if (cause instanceof ApiError) {
      if (cause.status === 409) return denied(review.kind === 'cancel-review'
        ? 'The ticket changed before cancellation. Reopen it to check its latest status.'
        : 'This exact request cannot be confirmed. Check your tickets before creating another.');
      if (cause.status === 400) return denied('The school helpdesk rejected this reviewed request. Return to see your options.');
    }
    return failure('We could not verify the result. Retry this same review or check your tickets. Do not start a duplicate request.');
  }
}
