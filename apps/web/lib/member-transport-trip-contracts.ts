import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const label = z.string().trim().min(1).max(120).refine((value) => !/\p{Cc}/u.test(value));
const encrypted = z.string().min(80).max(1536).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberTransportTripQuery = z.strictObject({
  view: z.enum(['self', 'children']).optional(),
  selection: encrypted.optional(),
  day: z.string().max(40).optional(),
}).refine(({ view, selection, day }) => (!selection || view === 'children') && (day === undefined || !!view));

export const privateTransportTrip = z.object({
  serviceOn: calendarDay, routeLabel: label, stopLabel: label,
  direction: z.enum(['PICKUP', 'DROP_OFF']), state: z.enum(['STARTED', 'ENDED', 'CANCELLED']),
  attendance: z.enum(['UNMARKED', 'BOARDED', 'ABSENT', 'DROPPED_OFF']),
  scheduledTime: z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/),
  timezone: z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/),
});
const schoolZone = z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/);
export const memberTripWindow = z.object({ schoolToday: calendarDay, earliestDay: calendarDay, timezone: schoolZone })
  .refine(({ schoolToday, earliestDay }) =>
    Date.parse(schoolToday + 'T00:00:00Z') - Date.parse(earliestDay + 'T00:00:00Z') === 31 * 86400000);
export type MemberTripWindow = z.output<typeof memberTripWindow>;
export function withinMemberTripWindow(window: MemberTripWindow, day: string) {
  return day >= window.earliestDay && day <= window.schoolToday;
}
export function adjacentMemberTripDays(window: MemberTripWindow, day: string) {
  const current=calendarDay.safeParse(day);
  if(!current.success||!withinMemberTripWindow(window,current.data))return {previous:null,next:null};
  // UTC is only a civil-date arithmetic surrogate, not a transport timezone.
  const midnight=Date.parse(current.data+'T00:00:00Z');
  const step=(offset:-1|1)=>new Date(midnight+offset*86_400_000).toISOString().slice(0,10);
  return {
    previous:current.data>window.earliestDay?step(-1):null,
    next:current.data<window.schoolToday?step(1):null,
  };
}
export const MEMBER_TRIP_LIMIT = 100;
export const memberTransportTrips = z.array(privateTransportTrip).max(MEMBER_TRIP_LIMIT);
export type MemberTransportTrip = z.output<typeof privateTransportTrip>;

export function exactTransportTripDay(records: MemberTransportTrip[], day: string) {
  return records.every((row) => row.serviceOn === day);
}

export function memberTransportTripUrl(school: string, view?: 'self' | 'children', selection?: string, day?: string) {
  const root = '/workspace/' + school + '/my-transport/trips';
  return view ? root + '?' + new URLSearchParams({ view, ...(selection ? { selection } : {}), ...(day ? { day } : {}) }) : root;
}
