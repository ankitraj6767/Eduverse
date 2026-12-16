import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { readLibraryCancellationReceipt } from './library-cancellation-wire';
import {
  LIBRARY_RESERVATION_PAGE, memberLibraryReservationCapability, memberLibraryReservation,
  memberLibraryReservationReceipt, orderedLibraryReservations, type LibraryReservationReview,
} from './member-library-reservation-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-library';
export async function getMemberLibraryReservationCapability(token: string, school: string) {
  return memberLibraryReservationCapability.parse(await (await response(base(school) + '/reservations/capabilities', token)).json());
}
export class UnverifiedMemberReservationHistory extends Error {
  constructor() { super('Incomplete private library reservation history'); }
}
export async function getMemberLibraryReservations(token: string, school: string, after?: string, child?: string) {
  const path = base(school) + '/reservations' + (child ? '/children/' + z.uuid().parse(child) : '');
  const search = new URLSearchParams({ limit: String(LIBRARY_RESERVATION_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const reply = await response(path + '?' + search, token);
  const media = reply.headers.get('content-type');
  if (reply.status !== 200 || reply.headers.has('content-range') || !media || media.includes(',') ||
      media.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new UnverifiedMemberReservationHistory();
  }
  const body:unknown = await reply.json().catch(() => { throw new UnverifiedMemberReservationHistory(); });
  const result = z.array(memberLibraryReservation).max(LIBRARY_RESERVATION_PAGE + 1).safeParse(body);
  if (!result.success || !orderedLibraryReservations(result.data, after)) throw new UnverifiedMemberReservationHistory();
  return result.data;
}
export async function confirmLibraryReservation(token: string, school: string, review: LibraryReservationReview) {
  const path = base(school) + '/books/' + review.book + '/reservations';
  if (review.kind === 'review-reserve') {
    const res = await response(path, token, { operationId: review.operation }, 'POST');
    const receipt = memberLibraryReservationReceipt.parse(await res.json());
    if (![200, 201].includes(res.status) || receipt.revision !== 0) throw new Error('Unexpected library reservation receipt');
    return { replay: res.status === 200 };
  }
  const res = await response(path + '/' + review.reservation + '/cancellation', token, { expectedRevision: review.revision }, 'PUT');
  const receipt = memberLibraryReservationReceipt.parse(await readLibraryCancellationReceipt(res));
  if (receipt.id !== review.reservation || receipt.revision !== 1) throw new Error('Unexpected library cancellation receipt');
  return { replay: false };
}
