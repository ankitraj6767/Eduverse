import { z } from 'zod';
import { calendarDay, calendarWindowSchema, type CalendarWindow } from './calendar-event-contracts.ts';

export const MY_CALENDAR_PAGE = 24;
const optionalLabel = (length: number) => z.string().trim().min(1).max(length).nullish().transform((label) => label ?? null);
export const publishedCalendarEvent = z.object({
  id: z.uuid(), title: z.string().trim().min(1).max(120), kind: z.enum(['EVENT', 'CLOSURE']),
  startsOn: calendarDay, endsOn: calendarDay, classLabel: optionalLabel(100), section: optionalLabel(80),
}).refine((row) => row.startsOn <= row.endsOn && (row.classLabel === null) === (row.section === null));
export type PublishedCalendarEvent = z.output<typeof publishedCalendarEvent>;

export function chooseCalendarRange(query: Record<string, string | string[] | undefined>) {
  // No timezone is inferred from the browser/server clock. Choose explicit school-local calendar dates.
  if (query.from === undefined && query.to === undefined && query.after === undefined) return { kind: 'empty' } as const;
  const range = calendarWindowSchema.safeParse(query);
  return range.success ? { kind: 'valid', range: range.data } as const : { kind: 'invalid' } as const;
}

export function inCalendarRange(row: PublishedCalendarEvent, { from, to }: CalendarWindow) {
  return row.startsOn <= to && row.endsOn >= from;
}

export function personalCalendarUrl(school: string, range?: CalendarWindow) {
  const root = '/workspace/' + school + '/my-calendar';
  return range ? root + '?' + new URLSearchParams({
    from: range.from, to: range.to, ...(range.after ? { after: range.after } : {}),
  }) : root;
}
