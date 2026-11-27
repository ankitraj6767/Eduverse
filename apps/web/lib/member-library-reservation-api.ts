import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  LIBRARY_RESERVATION_PAGE, memberLibraryReservationCapability, memberLibraryReservation,
  memberLibraryReservationReceipt, orderedLibraryReservations, type LibraryReservationReview,
} from './member-library-reservation-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-library';
export async function getMemberLibraryReservationCapability(token: string, school: string) {
  return memberLibraryReservationCapability.parse(await (await response(base(school) + '/reservations/capabilities', token)).json());
}
export async function getMemberLibraryReservations(token: string, school: string, after?: string, child?: string) {
  const path = base(school) + '/reservations' + (child ? '/children/' + z.uuid().parse(child) : '');
  const search = new URLSearchParams({ limit: String(LIBRARY_RESERVATION_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = z.array(memberLibraryReservation).max(LIBRARY_RESERVATION_PAGE + 1)
    .parse(await (await response(path + '?' + search, token)).json());
  if (!orderedLibraryReservations(result, after)) throw new Error('Unexpected private library reservation page');
  return result;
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
  const receipt = memberLibraryReservationReceipt.parse(await res.json());
  if (res.status !== 200 || receipt.id !== review.reservation || receipt.revision !== 1) throw new Error('Unexpected library cancellation receipt');
  return { replay: false };
}
