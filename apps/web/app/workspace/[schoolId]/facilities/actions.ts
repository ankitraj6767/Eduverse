'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { getFacilityCapabilities, getFacilityReservations, readFacilityOverlap, submitFacilityChange, type FacilityOverlapPreview } from '../../../../lib/facility-api';
import { FACILITY_PAGE, canFacilityWrite, facilityConfirm, facilityDateForm, facilityOffsetForm, facilityPrepare,
  facilityUrl, type FacilityDraft } from '../../../../lib/facility-contracts';
import { claimLegacyFacilityAction, finishLegacyFacilityAction } from '../../../../lib/facility-reschedule-ticket';
import { openFacility, sealFacility } from '../../../../lib/facility-ticket';
import { validFacilityOffsets, validFacilitySchedule, verifyFacilityBooking } from '../../../../lib/facility-time';

type Failure = { kind: 'denied' | 'error'; message: string };
export type FacilityPrepared = Failure | { kind: 'ready'; selection: string; draft: FacilityDraft; timezone: string; schedulePreview?: FacilityOverlapPreview };
export type FacilityOutcome = Failure | { kind: 'saved'; id: string; revision: number; message: string; reservationUrl?: string };
const deny = (message: string): Failure => ({ kind: 'denied', message });
const fail = (message: string): Failure => ({ kind: 'error', message });
const unavailable = () => deny('This facility selection or action is not available in your school workspace.');
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();
async function access(school: string) {
  const token = await sessionToken();
  if (!token || !(await memberships(token)).some(({ id }) => id === school)) return null;
  const caps = await getFacilityCapabilities(token, school);
  return { token, caps };
}
function accessFailure(error: unknown) {
  if (!(error instanceof ApiError)) return null;
  if (error.status === 401) return deny('Sign in again before continuing.');
  if ([403, 404].includes(error.status)) return unavailable();
  return null;
}
export async function listSchoolOffsets(raw: unknown): Promise<Failure | { kind: 'ready'; startOffsets: string[]; endOffsets: string[]; timezone: string }> {
  if (!await sameOrigin()) return unavailable();
  const input = facilityOffsetForm.safeParse(raw);
  if (!input.success) return fail('Choose exact local dates and minutes first.');
  const { school, startDay, startTime, endDay, endTime } = input.data;
  try {
    const actor = await access(school);
    if (!actor?.caps.canBook) return unavailable();
    const { timezone } = actor.caps;
    return { kind: 'ready', timezone, startOffsets: validFacilityOffsets(startDay, startTime, timezone), endOffsets: validFacilityOffsets(endDay, endTime, timezone) };
  } catch (error) { return accessFailure(error) ?? fail('The school time offsets could not be verified. Try again.'); }
}
export async function chooseFacilitySchedule(raw: unknown): Promise<Failure | { kind: 'ready'; url: string }> {
  if (!await sameOrigin()) return unavailable();
  const input = facilityDateForm.safeParse(raw);
  if (!input.success) return fail('Enter exact category and facility references and a date range.');
  const { school, window } = input.data;
  try {
    const actor = await access(school);
    if (!actor?.caps.canReadReservations) return unavailable();
    if (!validFacilitySchedule(actor.caps.schoolToday, window.from, window.to))
      return fail('Choose up to 31 school-local calendar days between 30 days before and 90 days after the school’s current date.');
    const selector = await sealFacility(key(), actor.token, school, { kind: 'schedule', ...window });
    return { kind: 'ready', url: facilityUrl(school, selector) };
  } catch (error) { return accessFailure(error) ?? fail('The private schedule could not be opened. Try again.'); }
}
export async function prepareFacilityChange(raw: unknown): Promise<FacilityPrepared> {
  if (!await sameOrigin()) return unavailable();
  const input = facilityPrepare.safeParse(raw);
  if (!input.success) return fail('Verify the exact references, dates, revision, and other reviewed values.');
  const { school, draft, row } = input.data;
  try {
    const actor = await access(school);
    if (!actor || !canFacilityWrite(actor.caps, draft.kind)) return unavailable();
    if (row) {
      if (!actor.caps.canReadReservations || !actor.caps.canManageReservations || draft.kind !== 'cancel') return unavailable();
      const chosen = await openFacility(key(), row, actor.token, school);
      if (chosen?.kind !== 'cancel-row' || chosen.category !== draft.category || chosen.facility !== draft.facility ||
        chosen.reservation !== draft.reservation || !validFacilitySchedule(actor.caps.schoolToday, chosen.from, chosen.to)) return unavailable();
      const current = (await getFacilityReservations(actor.token, school, chosen, chosen.from, chosen.to, chosen.after))
        .slice(0, FACILITY_PAGE).find(({ id }) => id === draft.reservation);
      if (!current || current.state !== 'BOOKED' || Date.parse(current.startsAt) <= Date.now())
        return deny('This row no longer shows an upcoming open reservation. Reopen its schedule.');
    }
    const { schoolToday, timezone } = actor.caps;
    if (draft.kind === 'book' && !verifyFacilityBooking(draft.startsAt, draft.endsAt, schoolToday, timezone))
      return fail('Use verified school offsets, a future date within 90 days, and 15 minutes to 8 hours ending the same day or at next midnight.');
    let schedulePreview: FacilityOverlapPreview | undefined;
    if (draft.kind === 'book' && actor.caps.canReadReservations) {
      // An optional observation cannot make book-only users reveal schedule data or block the underlying booking.
      const observed = await readFacilityOverlap(actor.token, school, draft).catch(() => 'unverified' as const);
      const latest = await getFacilityCapabilities(actor.token, school).catch((error: unknown) => {
        if (accessFailure(error)) throw error;
        return null;
      });
      if (latest && !latest.canBook) return unavailable();
      if (latest && (latest.timezone !== timezone || latest.schoolToday !== schoolToday))
        return fail('The school date or time zone changed. Review the booking time again.');
      schedulePreview = latest === null ? 'unverified' : latest.canReadReservations ? observed : undefined;
    }
    const change = draft.kind === 'book' ? { ...draft, operation: randomUUID() } : draft;
    return { kind: 'ready', draft, timezone, ...(schedulePreview === undefined ? {} : { schedulePreview }), selection: await sealFacility(key(), actor.token, school, { kind: 'review', change, ...(draft.kind==='book'?{bookingZone:timezone}:{}) }) };
  } catch (error) { return accessFailure(error) ?? fail('We could not prepare a review. No change was submitted.'); }
}
export async function confirmFacilityChange(raw: unknown): Promise<FacilityOutcome> {
  if (!await sameOrigin()) return unavailable();
  const input = facilityConfirm.safeParse(raw);
  if (!input.success) return deny('Review and confirm the exact change first.');
  const { school, selection } = input.data;
  let booking = false;
  let claim:ReturnType<typeof claimLegacyFacilityAction>=null;
  try {
    const actor = await access(school);
    if (!actor) return unavailable();
    const review = await openFacility(key(), selection, actor.token, school);
    if (review?.kind !== 'review' && review?.kind !== 'own-cancellation-review') return unavailable();
    const change = review.change;
    // A current book grant is required here even if the actor separately manages reservations.
    if (review.kind === 'own-cancellation-review' ? !actor.caps.canBook : !canFacilityWrite(actor.caps, change.kind))
      return unavailable();
    booking = change.kind === 'book';
    if(await sessionToken()!==actor.token)return unavailable();
    if(change.kind==='book'||change.kind==='cancel'){
      claim=claimLegacyFacilityAction(actor.token,school,change);
      if(!claim)return deny('An exact reservation change is unresolved. Check its recorded result before another action.');
    }
    const receipt = await submitFacilityChange(actor.token, school, change);
    const message = booking ? receipt.replay ? 'Original booking receipt confirmed. This does not confirm its current status.' : 'Facility booked.'
      : change.kind === 'cancel' ? 'Reservation cancelled.'
        : receipt.unchanged ? 'These settings already match. No change was recorded.' : 'Facility register change recorded.';
    const bookingZone = review.kind === 'review' ? review.bookingZone : undefined;
    const reservationUrl=change.kind==='book'&&actor.caps.canReadReservations&&bookingZone
      ? facilityUrl(school,await sealFacility(key(),actor.token,school,{
        kind:'booked-reservation',category:change.category,facility:change.facility,reservation:receipt.id,
        startsAt:change.startsAt,endsAt:change.endsAt,recordedZone:bookingZone,
      })):undefined;
    return { kind: 'saved', id: receipt.id, revision: receipt.revision, message,
      ...(reservationUrl?{reservationUrl}:{}) };
  } catch (error) {
    const authorization = accessFailure(error);
    if (authorization) return authorization;
    if (error instanceof ApiError && error.status === 409)
      return deny('The exact change was not accepted. A time, revision, state, or booking conflict may have changed. Check with an authorized staff member.');
    if (error instanceof ApiError && error.status === 400)
      return deny('The school did not accept these values. Check the current school date, offsets, and exact references.');
    return booking ? fail('We could not verify the booking. Retry this same review, not a duplicate.')
      : deny('We could not verify the change. Verify the current record before attempting another.');
  }finally{if(claim)finishLegacyFacilityAction(claim);}
}
