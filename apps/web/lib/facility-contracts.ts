import { z } from 'zod';

export const FACILITY_PAGE = 24;
export const facilityId = z.uuid().refine((value) => value === value.toLowerCase());
export const facilityDay = z.iso.date().refine((day) => day >= '0001-01-01' && day <= '9999-12-31');
export const facilityMinute = z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
export const facilityInstant = z.iso.datetime({ offset: true }).refine((value) => /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:00[+-]\d{2}:\d{2}$/.test(value));
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision = revision.max(Number.MAX_SAFE_INTEGER - 1);
const label = z.string().max(120).regex(/^[^\p{Cc}]+$/u).trim().min(1);
const categoryCode = z.string().max(32).trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/).transform((value) => value.toUpperCase());
const facilityCode = z.string().max(40).trim().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/).transform((value) => value.toUpperCase());
const capacity = z.number().int().min(1).max(10000);
const zone = z.string().min(1).max(64).refine((value) => {
  try { new Intl.DateTimeFormat('en', { timeZone: value }); return true; } catch { return false; }
});
const category = { category: facilityId };
const room = { ...category, facility: facilityId };
const target = { ...room, expectedRevision };
const period = { from: facilityDay, to: facilityDay };
const state = z.enum(['AVAILABLE','UNAVAILABLE','RETIRED']);
const opaque = z.string().min(80).max(4000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const facilityCaps = z.object({ canReadCatalogue: z.boolean(), canManageCatalogue: z.boolean(), canReadReservations: z.boolean(),
  canBook: z.boolean(), canManageReservations: z.boolean(), schoolToday: facilityDay, timezone: zone });
export const facilityCategory = z.object({ id: facilityId, code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/), label, enabled: z.boolean(), revision });
export const facilityItem = z.object({ id: facilityId, categoryId: facilityId, code: z.string().regex(/^[A-Z0-9][A-Z0-9._-]{0,39}$/),
  label, capacity, state, revision });
export const facilityReservation = z.object({ id: facilityId, startsAt: z.iso.datetime({ offset: true }), endsAt: z.iso.datetime({ offset: true }),
  timezone: zone, state: z.enum(['BOOKED','CANCELLED']), revision: revision.max(1) })
  .refine((row) => Date.parse(row.startsAt) < Date.parse(row.endsAt) && row.revision === (row.state === 'BOOKED' ? 0 : 1));
export const facilityReceipt = z.object({ id: facilityId, revision });

const categoryNew = { code: categoryCode, label };
const categoryEdit = { ...category, label, enabled: z.boolean(), expectedRevision };
const facilityNew = { ...category, code: facilityCode, label, capacity };
const facilityDetails = { ...target, label, capacity };
const facilityState = { ...target, state };
const reservationNew = { ...room, startsAt: facilityInstant, endsAt: facilityInstant };
const reservationCancel = { ...room, reservation: facilityId, expectedRevision: z.literal(0) };
export const facilityDraft = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('category-new'), ...categoryNew }),
  z.strictObject({ kind: z.literal('category-edit'), ...categoryEdit }),
  z.strictObject({ kind: z.literal('facility-new'), ...facilityNew }),
  z.strictObject({ kind: z.literal('facility-details'), ...facilityDetails }),
  z.strictObject({ kind: z.literal('facility-state'), ...facilityState }),
  z.strictObject({ kind: z.literal('book'), ...reservationNew }),
  z.strictObject({ kind: z.literal('cancel'), ...reservationCancel }),
]);
export const facilityReview = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('category-new'), ...categoryNew }),
  z.object({ kind: z.literal('category-edit'), ...categoryEdit }),
  z.object({ kind: z.literal('facility-new'), ...facilityNew }),
  z.object({ kind: z.literal('facility-details'), ...facilityDetails }),
  z.object({ kind: z.literal('facility-state'), ...facilityState }),
  z.object({ kind: z.literal('book'), ...reservationNew, operation: facilityId }),
  z.object({ kind: z.literal('cancel'), ...reservationCancel }),
]);
export const knownFacility = z.strictObject(room);
export const facilityWindow = z.strictObject({ ...room, ...period });
export const facilitySelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('categories'), after: facilityId.optional() }),
  z.object({ kind: z.literal('catalog'), ...category, categoryAfter: facilityId.optional(), after: facilityId.optional() }),
  z.object({ kind: z.literal('detail'), ...room,
    catalogueReturn: z.strictObject({ categoryAfter: facilityId.optional(), after: facilityId.optional() }).optional() }),
  z.object({ kind: z.literal('manage') }),
  z.object({ kind: z.literal('schedule-form'), exact: knownFacility.optional() }),
  z.object({ kind: z.literal('schedule'), ...room, ...period, after: facilityId.optional() }),
  z.object({ kind: z.literal('reservation-form'), action: z.enum(['book','cancel']), exact: knownFacility.optional() }),
  z.object({ kind: z.literal('cancel-row'), ...room, ...period, after: facilityId.optional(), reservation: facilityId }),
  z.strictObject({ kind: z.literal('booked-reservation'), ...reservationNew, reservation:facilityId, recordedZone:zone }),
  // Native stored offsets can serialize UTC as Z, unlike explicit booking input.
  z.strictObject({kind:z.literal('schedule-reservation'),...room,...period,after:facilityId.optional(),reservation:facilityId,
    startsAt:z.iso.datetime({offset:true}),endsAt:z.iso.datetime({offset:true}),recordedZone:zone})
    .refine(row=>row.from<=row.to&&(!row.after||row.after<row.reservation)&&Date.parse(row.startsAt)<Date.parse(row.endsAt)),
  z.object({ kind: z.literal('review'), change: facilityReview, bookingZone:zone.optional() }),
  z.strictObject({ kind: z.literal('own-cancellation-review'),
    change: z.strictObject({ kind: z.literal('cancel'), ...reservationCancel }) }),
]);
export const facilityQuery = z.strictObject({ selection: opaque.optional() });
export const facilityPrepare = z.strictObject({ school: facilityId, draft: facilityDraft, row: opaque.optional() });
export const facilityConfirm = z.strictObject({ school: facilityId, selection: opaque, confirmed: z.literal(true) });
export const facilityDateForm = z.strictObject({ school: facilityId, window: facilityWindow });
export const facilityOffsetForm = z.strictObject({ school: facilityId, startDay: facilityDay, startTime: facilityMinute,
  endDay: facilityDay, endTime: facilityMinute });
export type FacilityCaps = z.output<typeof facilityCaps>;
export type FacilityChoice = z.output<typeof facilitySelection>;
export type FacilityDraft = z.output<typeof facilityDraft>;
export type FacilityReview = z.output<typeof facilityReview>;
export type KnownFacility = z.output<typeof knownFacility>;
export type FacilityReservation = z.output<typeof facilityReservation>;
export const facilityName = {
  'category-new':'Create facility category', 'category-edit':'Edit facility category', 'facility-new':'Register facility',
  'facility-details':'Edit facility details', 'facility-state':'Change facility state', book:'Book facility', cancel:'Cancel reservation',
} as const;
export const facilityStateText = { AVAILABLE:'Available', UNAVAILABLE:'Unavailable', RETIRED:'Retired' } as const;
export function facilityUrl(school: string, selection?: string) {
  const path = '/workspace/' + school + '/facilities';
  return selection ? path + '?' + new URLSearchParams({ selection }) : path;
}
export function canFacilityWrite(caps: FacilityCaps, kind: FacilityDraft['kind']) {
  return kind === 'book' ? caps.canBook : kind === 'cancel' ? caps.canBook || caps.canManageReservations : caps.canManageCatalogue;
}
export function hasFacilities(caps: FacilityCaps) {
  return caps.canReadCatalogue || caps.canManageCatalogue || caps.canReadReservations || caps.canBook || caps.canManageReservations;
}
export function facilityNumber(raw: string, min: number, max: number) {
  if (!/^(0|[1-9][0-9]{0,15})$/.test(raw)) return undefined;
  const num = Number(raw);
  return Number.isSafeInteger(num) && num >= min && num <= max ? num : undefined;
}
export function orderedFacilities(rows: { id: string }[], after?: string) {
  return rows.every(({ id }) => {
    if (after && id <= after) return false;
    after = id;
    return true;
  });
}


// PostgreSQL UUID keysets compare bytes. This is a cursor, not a record ID:
// a predecessor may not retain the source UUID's variant bits.
export function facilityReservationPredecessor(raw:string){
  const value=BigInt('0x'+facilityId.parse(raw).replaceAll('-',''));
  if(value===0n)return null;
  const h=(value-1n).toString(16).padStart(32,'0');
  return [h.slice(0,8),h.slice(8,12),h.slice(12,16),h.slice(16,20),h.slice(20)].join('-');
}
