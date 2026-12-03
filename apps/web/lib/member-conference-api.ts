import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { linkedChildren } from './guardian-api';
import { CHILD_PAGE_SIZE } from './guardian-contracts';
import {
  MEMBER_CONFERENCE_PAGE, memberConferenceBooking, memberConferenceBookingPage, memberConferenceCapability, memberConferenceSlotPage,
  matchesConferenceOutcome, orderedConferencePage, type MemberConferenceReview,
} from './member-conference-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-conferences';
const forChild = (school: string, child: string) => root(school) + '/children/' + z.uuid().parse(child);
export async function memberConferencesEnabled(token: string, school: string) {
  return memberConferenceCapability.parse(await (await response(root(school) + '/capabilities', token)).json()).enabled;
}
export async function memberConferenceChildren(token: string, school: string, after?: string) {
  return linkedChildren(token, school, after, CHILD_PAGE_SIZE + 1);
}
export class IncompleteMemberConferencePage extends Error {
  constructor() { super('Incomplete member conference page'); }
}
export async function memberConferenceList(token: string, school: string, child: string, kind: 'slots' | 'reservations', after?: string) {
  const query = new URLSearchParams({
    limit: String(MEMBER_CONFERENCE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}),
  });
  const path = forChild(school, child) + '/' + kind + '?' + query;
  const result = await response(path, token);
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberConferencePage();
  }
  const body = await result.json();
  const rows = kind === 'slots' ? memberConferenceSlotPage.parse(body) : memberConferenceBookingPage.parse(body);
  if (!orderedConferencePage(rows, after)) throw new Error('Unexpected private conference page');
  return rows;
}
export async function submitMemberConference(token: string, school: string, review: MemberConferenceReview) {
  const path = forChild(school, review.child) + (review.operation === 'book'
    ? '/slots/' + review.item.id + '/reservation' : '/reservations/' + review.item.id + '/cancel');
  const result = await response(path, token, undefined, review.operation === 'book' ? 'POST' : 'PUT');
  if (!(result.status === 200 || (review.operation === 'book' && result.status === 201))) throw new Error('Unexpected conference response');
  const booking = memberConferenceBooking.parse(await result.json());
  if (!matchesConferenceOutcome(review, booking)) throw new Error('Unexpected conference acknowledgment');
  return booking;
}
