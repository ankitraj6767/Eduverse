import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { linkedChildren } from './guardian-api';
import { CHILD_PAGE_SIZE,childSchema } from './guardian-contracts';
import { ownActiveConferenceReservation, ownConferenceReservationQuery, readConferenceReservationBody, UnverifiedConferenceReservation } from './member-conference-reservation-read';
import {
  MEMBER_CONFERENCE_PAGE, memberConferenceBooking, memberConferenceBookingPage, memberConferenceCapability, memberConferenceSlotPage,
  matchesConferenceOutcome, orderedConferencePage, type MemberConferenceReview,
} from './member-conference-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-conferences';
const forChild = (school: string, child: string) => root(school) + '/children/' + z.uuid().parse(child);
export async function memberConferencesEnabled(token: string, school: string, requireComplete = false) {
  const result = await response(root(school) + '/capabilities', token);
  if (requireComplete) return readConferenceReservationBody(result, (raw) => memberConferenceCapability.parse(raw).enabled);
  return memberConferenceCapability.parse(await result.json()).enabled;
}
export async function memberConferenceChildren(token: string, school: string, after?: string, requireComplete = false) {
  if (!requireComplete) return linkedChildren(token, school, after, CHILD_PAGE_SIZE + 1);
  const size = CHILD_PAGE_SIZE + 1;
  const query = new URLSearchParams({ limit: String(size), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response('/api/v1/schools/' + z.uuid().parse(school) + '/my-children?' + query, token);
  // A complete page can contain 25 Unicode names, unlike the one-record receipt.
  return readConferenceReservationBody(result, (raw) => {
    const rows = z.array(childSchema).max(size).parse(raw);
    let previous = after?.toLowerCase();
    for (const row of rows) {
      const id = row.studentId.toLowerCase();
      if (previous !== undefined && id <= previous) throw new UnverifiedConferenceReservation();
      previous = id;
    }
    return rows;
  }, 32_768);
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
export async function exactActiveMemberConferenceReservation(token:string,school:string,child:string,booking:string){
  const query=ownConferenceReservationQuery(booking);
  const result=await response(forChild(school,child)+'/reservations?'+query,token);
  return readConferenceReservationBody(result,(raw)=>
    ownActiveConferenceReservation(booking,memberConferenceBookingPage.max(1).parse(raw)));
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
