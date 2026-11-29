import { z } from 'zod';

const label = z.string().trim().min(1).max(100);
const calendarDate = z.iso.date().refine((value) => value >= '1900-01-01');
const termFields = z.object({ label, startsOn: calendarDate, endsOn: calendarDate });
export const termSchema = termFields.extend({ id: z.uuid() }).refine(({ startsOn, endsOn }) => startsOn <= endsOn);
export const newTermSchema = termFields.refine(({ startsOn, endsOn }) => startsOn <= endsOn);
export const subjectSchema = z.object({ id: z.uuid(), code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}$/), label });
export const newSubjectSchema = z.object({ code: z.string().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,23}$/), label });

export const WEEKDAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'] as const;
// The term is an inclusive school-local date window, not a pair of device-local instants.
export function termWeekdays({ startsOn, endsOn }: Pick<z.output<typeof termSchema>, 'startsOn' | 'endsOn'>) {
  const start = new Date(startsOn + 'T00:00:00Z');
  const span = (Date.parse(endsOn + 'T00:00:00Z') - start.getTime()) / 86_400_000;
  const first = start.getUTCDay() || 7; // ISO weekday: Sunday is 7.
  return WEEKDAYS.map((label, index) => ({ label, value: index + 1 }))
    .filter(({ value }) => (value + 7 - first) % 7 <= span);
}
const clock = z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/);
const weekday = z.number().int().min(1).max(7);
export const periodSchema = z.object({
  id: z.uuid(), subjectId: z.uuid(), subjectCode: subjectSchema.shape.code, subjectLabel: label,
  weekday, startsAt: clock, endsAt: clock, room: z.string().max(100).nullable(),
}).refine(({ startsAt, endsAt }) => startsAt < endsAt);
export const newPeriodSchema = z.object({
  subjectId: z.uuid(),
  weekday: z.string().regex(/^[1-7]$/).transform(Number).pipe(weekday),
  startsAt: clock, endsAt: clock,
  room: z.string().trim().max(100).transform((value) => value || null),
  teacherSubject: z.string().max(255).refine((value) => value.trim() === value && !/[\x00-\x1F\x7F]/.test(value))
    .transform((value) => value || null),
}).refine(({ startsAt, endsAt }) => startsAt < endsAt);
