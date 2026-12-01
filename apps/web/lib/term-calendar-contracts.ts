import { z } from 'zod';
import { CALENDAR_MANAGE, CALENDAR_READ, calendarWindowSchema } from './calendar-event-contracts.ts';
import { ACADEMICS_READ, schoolIdSchema } from './contracts.ts';

const DAY = 86_400_000;
const DAYS_PER_WINDOW = 367; // The native inclusive window limit is a difference of 366 days.
const date = (ms: number) => new Date(ms).toISOString().slice(0, 10);

export const termCalendarQuery = z.object({
  year: schoolIdSchema,
  term: schoolIdSchema,
  window: z.string().regex(/^(0|[1-9][0-9]{0,3})$/).transform(Number).optional(),
  page: z.string().max(1900).regex(/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/).optional(),
}).strict();

export function canReadTermCalendar(permissions: readonly string[]) {
  return permissions.includes(ACADEMICS_READ) &&
    (permissions.includes(CALENDAR_READ) || permissions.includes(CALENDAR_MANAGE));
}

export function termCalendarPath(school: string, year: string, term: string, window = 0, page?: string) {
  return '/workspace/' + school + '/curriculum/calendar?' + new URLSearchParams({
    year, term, ...(window ? { window: String(window) } : {}), ...(page ? { page } : {}),
  });
}

export function termCalendarWindow(
  year: { startsOn: string; endsOn: string }, term: { startsOn: string; endsOn: string }, index: number,
) {
  if (!Number.isSafeInteger(index) || index < 0 || term.startsOn < year.startsOn || term.endsOn > year.endsOn) return null;
  const first = Date.parse(term.startsOn), last = Date.parse(term.endsOn);
  const from = first + index * DAYS_PER_WINDOW * DAY;
  if (!Number.isFinite(from) || !Number.isFinite(last) || from > last) return null;
  const to = Math.min(last, from + (DAYS_PER_WINDOW - 1) * DAY);
  const input = calendarWindowSchema.safeParse({ from: date(from), to: date(to) });
  return input.success ? { ...input.data, previous: index > 0, next: to < last } : null;
}
