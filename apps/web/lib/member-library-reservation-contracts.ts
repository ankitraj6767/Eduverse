import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const day = z.iso.date().refine((value) => value >= '0001-01-01' && value <= '9999-12-31');
const opaque = z.string().min(80).max(2600).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const state = z.enum(['WAITING', 'READY', 'CANCELLED', 'FULFILLED', 'EXPIRED']);
const clean = (value: string) => !/[\p{Cc}\p{Cf}]/u.test(value);
const catalogue = { search: z.string().max(80).refine(clean), after: id.optional() };
const exact = { book: id, reservation: id, revision: z.literal(0) };
export const LIBRARY_RESERVATION_PAGE = 24;
export const memberLibraryReservationCapability = z.object({
  enabled: z.boolean(), canReadLinkedChildren: z.boolean(),
});
export const memberLibraryReservation = z.object({
  id, bookId: id, title: z.string().trim().min(1).max(180).refine(clean), state,
  position: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER).nullable(), expiresOn: day,
  revision: z.union([z.literal(0), z.literal(1)]),
}).refine(({ state, position, revision }) => {
  if (state === 'WAITING') return revision === 0;
  if (state === 'READY') return revision === 0 && position !== null;
  if (state === 'EXPIRED') return position === null;
  return revision === 1 && position === null;
});
export const memberLibraryReservationReceipt = z.object({ id, revision: z.union([z.literal(0), z.literal(1)]) });
export const libraryReservationQuery = z.strictObject({ selection: opaque.optional() });
export const libraryReservationChoice = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('self'), after: id.optional() }),
  z.object({ kind: z.literal('child'), child: id, childAfter: id.optional(), after: id.optional() }),
  z.object({ kind: z.literal('reserve'), book: id, ...catalogue }),
  z.object({ kind: z.literal('cancel'), ...exact, after: id.optional() }),
  z.object({ kind: z.literal('review-reserve'), book: id, operation: id }),
  z.object({ kind: z.literal('review-cancel'), ...exact, after: id.optional() }),
]);
export const libraryReservationConfirm = z.strictObject({ school: id, selection: opaque, confirmed: z.literal(true) });
export type LibraryReservationChoice = z.output<typeof libraryReservationChoice>;
export type LibraryReservationReview = Extract<LibraryReservationChoice, { kind: 'review-reserve' | 'review-cancel' }>;
export type LibraryReservationRow = z.output<typeof memberLibraryReservation>;

export function libraryReservationUrl(school: string, selection?: string) {
  const path = '/workspace/' + school + '/my-library/reservations';
  return selection ? path + '?' + new URLSearchParams({ selection }) : path;
}
export function orderedLibraryReservations(rows: LibraryReservationRow[], after?: string) {
  return rows.every(({ id }) => {
    if (after && id <= after) return false;
    after = id;
    return true;
  });
}
export const canCancelLibraryReservation = ({ state, revision }: LibraryReservationRow) => revision === 0 && (state === 'WAITING' || state === 'READY');
export const libraryReservationStateText = {
  WAITING: 'Waiting', READY: 'Ready', CANCELLED: 'Cancelled', FULFILLED: 'Fulfilled', EXPIRED: 'Expired',
} as const;
