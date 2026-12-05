const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const noUuid = '00000000-0000-0000-0000-000000000000';
const clock = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;
const date = /^(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}$/;

export type RegularClass = { schoolId: string; yearId: string; classId: string };
export type RegularSelection = RegularClass & { termId: string };
export type OwnRegularPeriod = { id: string; subjectCode: string; subjectLabel: string; weekday: number; startsAt: string; endsAt: string };
export type OwnRegularTimetable = RegularSelection & { termStartsOn: string; termEndsOn: string; periods: OwnRegularPeriod[] };
export type RegularTerm = { id: string; label: string; startsOn: string; endsOn: string };
type Window = { startsOn: string; endsOn: string };

export function regularId(value: unknown): value is string {
  return typeof value === 'string' && value !== noUuid && uuid.test(value);
}
function requireIds(values: string[]) {
  if (!values.every(regularId)) throw new Error('Invalid assigned timetable selection');
}
export function ownRegularTimetablePath(scope: RegularClass, term?: string) {
  requireIds([scope.schoolId, scope.yearId, scope.classId, ...(term !== undefined ? [term] : [])]);
  const query = new URLSearchParams({ year: scope.yearId, class: scope.classId, ...(term !== undefined ? { term } : {}) });
  return '/workspace/' + scope.schoolId + '/my-regular-timetable?' + query;
}
function classApi(scope: RegularClass) {
  requireIds([scope.schoolId, scope.yearId, scope.classId]);
  return '/api/v1/schools/' + scope.schoolId + '/academic-years/' + scope.yearId + '/classes/' + scope.classId;
}
export function ownRegularTermsApiPath(scope: RegularClass) { return classApi(scope) + '/timetable-terms'; }
export function ownRegularTimetableApiPath(selected: RegularSelection) {
  requireIds([selected.termId]);
  return classApi(selected) + '/terms/' + selected.termId + '/my-regular-timetable';
}

export async function readCompleteTimetableJson(reply: Response, bound: number, requireNoStore: boolean): Promise<unknown> {
  const mime = (reply.headers.get('content-type') ?? '').trim();
  const cache = (reply.headers.get('cache-control') ?? '').toLowerCase().split(',').map((p) => p.trim());
  const length = reply.headers.get('content-length');
  if (reply.status !== 200 || reply.headers.has('content-range') || !reply.body ||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime) ||
      cache.some((p) => /^public(?:\s*=|$)/.test(p)) || (requireNoStore && !cache.includes('no-store')) ||
      (length !== null && (!/^[0-9]{1,7}$/.test(length) || Number(length) > bound))) {
    void reply.body?.cancel().catch(() => {});
    return null;
  }
  const reader = reply.body.getReader();
  const buffer = new Uint8Array(bound);
  let offset = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      if (part.value.length > bound - offset) {
        void reader.cancel().catch(() => {});
        return null;
      }
      buffer.set(part.value, offset);
      offset += part.value.length;
    }
    if (length !== null && !reply.headers.has('content-encoding') && offset !== Number(length)) return null;
    return JSON.parse(new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(buffer.subarray(0, offset)));
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}
function exact(value: unknown, keys: readonly string[]): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    && Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}
function realDate(value: unknown): value is string {
  if (typeof value !== 'string' || !date.test(value)) return false;
  const d = new Date(value + 'T00:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === value;
}
function validWindow(from: unknown, to: unknown, within: Window) {
  return realDate(from) && realDate(to) && realDate(within.startsOn) && realDate(within.endsOn)
    && from >= within.startsOn && to <= within.endsOn && from <= to;
}
function label(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0 && value.length <= 120;
}
function validTerm(value: unknown, within: Window): value is RegularTerm {
  return exact(value, ['id', 'label', 'startsOn', 'endsOn']) && regularId(value.id)
    && label(value.label) && validWindow(value.startsOn, value.endsOn, within);
}
function validPeriod(value: unknown): value is OwnRegularPeriod {
  return exact(value, ['id', 'subjectCode', 'subjectLabel', 'weekday', 'startsAt', 'endsAt']) && regularId(value.id)
    && typeof value.subjectCode === 'string' && /^[A-Z0-9][A-Z0-9_-]{0,23}$/.test(value.subjectCode)
    && label(value.subjectLabel)
    && typeof value.weekday === 'number' && Number.isInteger(value.weekday) && value.weekday >= 1 && value.weekday <= 7
    && typeof value.startsAt === 'string' && clock.test(value.startsAt)
    && typeof value.endsAt === 'string' && clock.test(value.endsAt) && value.startsAt < value.endsAt;
}
function uniqueIds(items: { id: string }[]) { return new Set(items.map(({ id }) => id)).size === items.length; }

export async function verifiedOwnRegularTerms(reply: Response, within: Window): Promise<RegularTerm[] | null> {
  const data = await readCompleteTimetableJson(reply, 65_536, false);
  // The existing term picker endpoint stops at 100 without any continuation.
  if (!Array.isArray(data) || data.length >= 100 || !data.every((row) => validTerm(row, within)) || !uniqueIds(data)) return null;
  return data;
}
export async function verifiedOwnRegularTimetable(reply: Response, selected: RegularSelection, within: Window): Promise<OwnRegularTimetable | null> {
  const data = await readCompleteTimetableJson(reply, 524_288, true);
  if (!exact(data, ['schoolId', 'yearId', 'classId', 'termId', 'termStartsOn', 'termEndsOn', 'periods']) ||
      data.schoolId !== selected.schoolId || data.yearId !== selected.yearId || data.classId !== selected.classId ||
      data.termId !== selected.termId || !validWindow(data.termStartsOn, data.termEndsOn, within) ||
      !Array.isArray(data.periods) || data.periods.length > 500 || !data.periods.every(validPeriod) ||
      !uniqueIds(data.periods)) return null;
  const order = data.periods.map(({ weekday, startsAt, id }) => String(weekday) + startsAt + id);
  if (!order.every((row, i) => i === 0 || order[i - 1] < row)) return null;
  return { ...selected, termStartsOn: data.termStartsOn as string, termEndsOn: data.termEndsOn as string, periods: data.periods };
}
