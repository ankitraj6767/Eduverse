'use server';

import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../../lib/auth';
import { confirmLibraryReservation, getMemberLibraryReservationCapability } from '../../../../../lib/member-library-reservation-api';
import { libraryReservationConfirm, libraryReservationUrl } from '../../../../../lib/member-library-reservation-contracts';
import { openLibraryReservation, sealLibraryReservation } from '../../../../../lib/member-library-reservation-ticket';

type Failure = { kind: 'denied' | 'error'; message: string };
export type LibraryReserveOutcome = Failure | { kind: 'saved'; url: string; message: string };
const deny = (message: string): Failure => ({ kind:'denied', message });
const unavailable = () => deny('This review is not available for the current verified library account.');

export async function applyMemberLibraryReservation(raw: unknown): Promise<LibraryReserveOutcome> {
  if ((await headers()).get('origin') !== appOrigin()) return deny('This request is not permitted.');
  const input = libraryReservationConfirm.safeParse(raw);
  if (!input.success) return deny('Open and confirm the exact reservation review first.');
  const { school, selection } = input.data;
  const token = await sessionToken();
  if (!token) return deny('Sign in again and reopen the library.');
  const review = await openLibraryReservation(key(), selection, token, school);
  if (!(review?.kind === 'review-reserve' || review?.kind === 'review-cancel')) return unavailable();
  try {
    if (!(await memberships(token)).some(({ id }) => id === school) ||
      !(await getMemberLibraryReservationCapability(token, school)).enabled) return unavailable();
    const outcome = await confirmLibraryReservation(token, school, review);
    // A cancellation was reviewed on an already verified own-history page.
    // Carry its cursor only to that read-only view, never to the mutation.
    const location = await sealLibraryReservation(key(), token, school,
      { kind:'self', after:review.kind === 'review-cancel' ? review.after : undefined });
    const message = review.kind === 'review-cancel' ? 'Reservation cancelled.' : outcome.replay
      ? 'Original reservation receipt confirmed. Check history for its current status.'
      : 'Reservation recorded. Check history for its current status.';
    return { kind:'saved', url:libraryReservationUrl(school, location), message };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 401) return deny('Sign in again and reopen the library.');
      if ([403,404].includes(cause.status)) return unavailable();
      if (cause.status === 409) return deny(review.kind === 'review-reserve'
        ? 'The library did not accept this reservation. Check your history, then reopen the title or ask the school library.'
        : 'This reservation changed or expired before cancellation. Check your history.');
      if (cause.status === 400) return deny('The library did not accept this reviewed change. Reopen your history or the catalogue.');
    }
    return review.kind === 'review-reserve'
      ? { kind:'error', message:'We could not verify the reservation. Retry this same review, not a duplicate.' }
      : deny('We could not verify the cancellation. Check the current status before attempting another.');
  }
}
