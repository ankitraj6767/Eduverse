import { z } from 'zod';

export const CALENDAR_READ = 'calendar.read';
export const CALENDAR_MANAGE = 'calendar.manage';
export const CALENDAR_EVENT_PAGE = 24;
const dayMs = 24 * 60 * 60 * 1000;
const id = z.uuid();
export const calendarDay = z.iso.date().refine((value) => value >= '1900-01-01' && value <= '9999-12-31');
const windowAllowed = (from: string, to: string) => from <= to && Date.parse(to) - Date.parse(from) <= 366 * dayMs;
export const calendarWindowSchema = z.object({ from: calendarDay, to: calendarDay, after: id.optional() })
  .refine(({ from, to }) => windowAllowed(from, to));
const title = z.string().trim().min(1).max(120).refine((value) => !/[\p{Cc}\p{Cf}]/u.test(value));
const kind = z.enum(['EVENT', 'CLOSURE']);
const state = z.enum(['DRAFT', 'PUBLISHED', 'CANCELLED']);
const dates = { startsOn: calendarDay, endsOn: calendarDay };
export const newCalendarEventSchema = z.object({
  yearId: id, classId: id.nullable(), title, kind, ...dates,
}).refine(({ startsOn, endsOn }) => windowAllowed(startsOn, endsOn));
export const calendarEventSchema = z.object({
  id, yearId: id, classId: id.nullish().transform((value) => value ?? null), title, kind, ...dates, state,
  yearLabel: z.string().trim().min(1).max(100).optional(),
  classLabel: z.string().trim().min(1).max(100).nullish(),
  section: z.string().trim().min(1).max(80).nullish(),
  revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
}).refine(({ startsOn, endsOn }) => windowAllowed(startsOn, endsOn));
export const calendarStateInput = z.object({
  state,
  expectedRevision: z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export type CalendarWindow = z.output<typeof calendarWindowSchema>;
export type CalendarEvent = z.output<typeof calendarEventSchema>;
export type NewCalendarEvent = z.output<typeof newCalendarEventSchema>;
export type CalendarStateInput = z.output<typeof calendarStateInput>;

export function calendarDraftUnconfirmed(verifyWindow?: Pick<CalendarWindow, 'from' | 'to'>) {
  return { kind: 'uncertain' as const, verifyWindow,
    message: 'Could not confirm whether the private calendar draft was saved. Check the calendar before creating another draft.' };
}

export function defaultCalendarWindow(now: number): CalendarWindow {
  return { from: new Date(now - 7 * dayMs).toISOString().slice(0, 10), to: new Date(now + 30 * dayMs).toISOString().slice(0, 10) };
}
export function calendarTransitions(event: CalendarEvent): CalendarStateInput['state'][] {
  if (event.revision >= Number.MAX_SAFE_INTEGER || event.state === 'CANCELLED') return [];
  return event.state === 'DRAFT' ? ['PUBLISHED', 'CANCELLED'] : ['DRAFT', 'CANCELLED'];
}
export function calendarAudience(event: CalendarEvent) {
  if (!event.classId) return 'School-wide';
  if (event.classLabel && event.section) return 'Class-specific: ' + event.classLabel + ' · Section ' + event.section;
  return 'Class-specific';
}
export function calendarEventUrl(schoolId: string, view?: CalendarWindow) {
  const base = '/workspace/' + schoolId + '/calendar-events';
  return view ? base + '?' + new URLSearchParams({ from: view.from, to: view.to, ...(view.after ? { after: view.after } : {}) }) : base;
}

/** Navigation only. The publication check continues to read its own exact date and revision. */
export function calendarPublicationReturn(eventId: string, source: unknown): CalendarWindow | undefined {
  const parsed = calendarWindowSchema.safeParse(source);
  if (!parsed.success) return undefined;
  const { from, to, after } = parsed.data;
  const cursor = after?.toLowerCase();
  if (cursor && cursor >= eventId.toLowerCase()) return undefined;
  return { from, to, after: cursor };
}
export function calendarEventPublicationUrl(schoolId: string, eventId: string, on: string, revision: number, source?: CalendarWindow) {
  const view = calendarPublicationReturn(eventId, source);
  return calendarEventUrl(schoolId) + '/' + eventId + '/publication?' + new URLSearchParams({
    on, revision: String(revision),
    ...(view ? { calendarFrom: view.from, calendarTo: view.to, ...(view.after ? { calendarAfter: view.after } : {}) } : {}),
  });
}
