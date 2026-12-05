import { readCompleteTimetableJson, regularId } from './own-regular-timetable.ts';

type RecordedPeriod = { id: string; subjectCode: string; subjectLabel: string; startsAt: string; endsAt: string };
type RecordedLearnerDay = { regularPeriods: RecordedPeriod[] };
const clock = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;

export function learnerDayDate(value: unknown): value is string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.length !== 10 || value < '1900-01-01') return false;
  const parsed = new Date(value + 'T00:00:00Z');
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function learnerDaySelection(query: Record<string, string | string[] | undefined>) {
  const keys = Object.keys(query);
  if (!keys.length) return { kind: 'choose' } as const;
  if (keys.length === 1 && keys[0] === 'on' && learnerDayDate(query.on)) return { kind: 'selected', date: query.on } as const;
  return { kind: 'invalid' } as const;
}

function requireScope(schoolId: string, date?: string) {
  if (schoolId.length !== 36 || !regularId(schoolId) || (date !== undefined && !learnerDayDate(date)))
    throw new Error('Invalid learner timetable selection');
}

export function learnerDayPagePath(schoolId: string, date?: string) {
  requireScope(schoolId, date);
  return '/workspace/' + schoolId + '/student/timetable' + (date === undefined ? '' : '?' + new URLSearchParams({ on: date }));
}

export function learnerDayApiPath(schoolId: string, date: string) {
  requireScope(schoolId, date);
  return '/api/v1/schools/' + schoolId + '/my-timetable/day?' + new URLSearchParams({ on: date });
}

function exact(value: unknown, keys: readonly string[]): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value) &&
    Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}
function id(value: unknown) { return regularId(value) && value.length === 36; }
function validTime(value: unknown): value is string {
  return typeof value === 'string' && value.length === 5 && clock.test(value);
}
function validPeriod(value: unknown): value is RecordedPeriod {
  return exact(value, ['id', 'subjectCode', 'subjectLabel', 'startsAt', 'endsAt']) && id(value.id) &&
    typeof value.subjectCode === 'string' && /^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/u.test(value.subjectCode) &&
    typeof value.subjectLabel === 'string' && value.subjectLabel.trim().length > 0 && value.subjectLabel.length <= 100 &&
    validTime(value.startsAt) && validTime(value.endsAt) && value.startsAt < value.endsAt;
}

/** Bind the native own-account result to precisely one selected school and date before rendering any period. */
export async function verifiedLearnerDay(reply: Response, schoolId: string, date: string): Promise<RecordedLearnerDay | null> {
  requireScope(schoolId, date);
  const data = await readCompleteTimetableJson(reply, 524_288, true);
  if (!exact(data, ['schoolId', 'on', 'yearId', 'classId', 'termId', 'regularPeriods']) ||
      data.schoolId !== schoolId || data.on !== date || !id(data.yearId) || !id(data.classId) || !id(data.termId) ||
      !Array.isArray(data.regularPeriods) || data.regularPeriods.length > 500 || !data.regularPeriods.every(validPeriod))
    return null;
  const periods: RecordedPeriod[] = data.regularPeriods;
  if (new Set(periods.map(({ id }) => id)).size !== periods.length) return null;
  const order = periods.map(({ startsAt, endsAt, id }) => startsAt + endsAt + id);
  if (!order.every((key, i) => i === 0 || order[i - 1] < key)) return null;
  return { regularPeriods: periods };
}
