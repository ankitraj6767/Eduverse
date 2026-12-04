import { z } from 'zod';

export const MEMBER_CONFERENCE_PAGE = 24;
const id = z.uuid().refine((value) => value === value.toLowerCase());
const label = z.string().trim().min(1).max(120).refine((value) => !/\p{Cc}/u.test(value));
const instant = z.iso.datetime({ offset: true }).refine((value) => Number.isFinite(Date.parse(value)));
const schoolTimezone = z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/).refine((value) => {
  try { new Intl.DateTimeFormat('en-GB', { timeZone: presentationTimeZone(value) }); return true; } catch { return false; }
});
const selection = z.string().min(80).max(3000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberConferenceQuery = z.strictObject({ selection: selection.optional() });
export const conferenceConfirmation = z.strictObject({ school: id, selection, confirmed: z.literal(true) });
export const memberConferenceCapability = z.object({ enabled: z.boolean() });
const shape = { id, label, facilitatorLabel: label, startsAt: instant, endsAt: instant, timezone: schoolTimezone };
const correctRange = ({ startsAt, endsAt }: { startsAt: string; endsAt: string }) => Date.parse(startsAt) < Date.parse(endsAt);
export const memberConferenceSlot = z.object(shape).refine(correctRange);
export const memberConferenceBooking = z.object({ ...shape, active: z.boolean(), canCancel: z.boolean() })
  .refine(correctRange).refine(({ active, canCancel }) => active || !canCancel);
export const memberConferenceSlotPage = z.array(memberConferenceSlot).max(MEMBER_CONFERENCE_PAGE + 1);
export const memberConferenceBookingPage = z.array(memberConferenceBooking.refine(({ active }) => active)).max(MEMBER_CONFERENCE_PAGE + 1);
const child = { child: id, childAfter: id.optional() };
const browsePage = { slotsAfter: id.optional(), ownAfter: id.optional() };
export const memberConferenceSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('children'), after: id }),
  z.object({ kind: z.literal('child'), ...child, ...browsePage }),
  z.strictObject({ kind: z.literal('reservation-status'), ...child, ...browsePage, booking: id }),
  z.object({ kind: z.literal('review'), ...child, ...browsePage, operation: z.enum(['book', 'cancel']), item: memberConferenceSlot }),
]);

export type MemberConferenceItem = z.output<typeof memberConferenceSlot>;
export type MemberConferenceSelection = z.output<typeof memberConferenceSelection>;
export type MemberConferenceReview = Extract<MemberConferenceSelection, { kind: 'review' }>;
export function orderedConferencePage(items: MemberConferenceItem[], after?: string) {
  let last = after;
  for (const item of items) {
    if (last && item.id <= last) return false;
    last = item.id;
  }
  return true;
}
export function matchesConferenceOutcome(
  review: MemberConferenceReview,
  result: z.output<typeof memberConferenceBooking>,
) {
  const { item, operation } = review;
  return result.active === (operation === 'book') && (operation === 'book' || result.id === item.id) &&
    item.label === result.label && item.facilitatorLabel === result.facilitatorLabel && item.timezone === result.timezone &&
    item.startsAt === result.startsAt && item.endsAt === result.endsAt;
}
function presentationTimeZone(zone: string) {
  return zone === 'UT' ? 'UTC' : zone.replace(/^(?:UTC|GMT|UT)(?=[+-]\d{2}:\d{2}$)/, '');
}
export function showConferenceTime(instant: string, timezone: string) {
  return new Intl.DateTimeFormat('en-GB', { timeZone: presentationTimeZone(timezone),
    year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false, timeZoneName: 'shortOffset' }).format(new Date(instant));
}
export function memberConferenceUrl(school: string, ticket?: string) {
  const root = '/workspace/' + school + '/my-conferences';
  return ticket ? root + '?' + new URLSearchParams({ selection: ticket }) : root;
}
