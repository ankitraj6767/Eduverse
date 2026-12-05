const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const day = /^\d{4}-\d{2}-\d{2}$/;
const instant = /^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.(\d{1,9}))?(?:Z|[+-](?:(?:0\d|1[0-7]):[0-5]\d|18:00))$/;
const dayMs = 86_400_000;

export type OwnUpcomingTarget = { school: string; category: string; facility: string; from: string; to: string };
type Reservation = { id: string; startsAt: string; endsAt: string; timezone: string; state: 'BOOKED'; revision: 0 };
type Verified = { kind: 'verified'; from: string; to: string; timezone: string; reservations: Reservation[] };
export type OwnUpcomingResult = Verified | { kind: 'unavailable' | 'overflow' };

function dayValue(value: string) {
  if (!day.test(value) || value < '0001-01-01') return NaN;
  const timestamp = Date.parse(value);
  return Number.isFinite(timestamp) && new Date(timestamp).toISOString().slice(0, 10) === value ? timestamp : NaN;
}
export function validOwnUpcomingWindow(today: string, from: string, to: string) {
  const open = dayValue(today), first = dayValue(from), last = dayValue(to);
  return open <= first && first <= last && last - first <= 30 * dayMs && last - open <= 90 * dayMs;
}
export function ownUpcomingPath({ school, category, facility, from, to }: OwnUpcomingTarget) {
  if (![school, category, facility].every(id => uuid.test(id)) || !validOwnUpcomingWindow(from, from, to))
    throw new Error('Invalid facility or date references');
  return '/api/v1/schools/' + school + '/facilities/categories/' + category + '/items/' + facility +
    '/reservations/mine/upcoming?' + new URLSearchParams({ from, to });
}
export async function readOwnUpcomingPrivateJson(result: Response): Promise<unknown> {
  if (result.status !== 200 || result.headers.has('content-range') || !result.body ||
      result.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store' ||
      result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  const reader = result.body.getReader();
  try {
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let bytes = 0, text = '';
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > 48 * 1024) return null;
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode()) as unknown;
  } catch { return null; }
  finally { await reader.cancel().catch(() => {}); reader.releaseLock(); }
}
function exactKeys(value: unknown, keys: string[]): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value) &&
    Object.keys(value).length === keys.length && keys.every(key => Object.hasOwn(value, key));
}
function zonedDay(format: Intl.DateTimeFormat, millis: number) {
  const parts = Object.fromEntries(format.formatToParts(millis).map(({ type, value }) => [type, value]));
  return parts.year.padStart(4, '0') + '-' + parts.month + '-' + parts.day;
}
function timestamp(value: string) {
  const match = instant.exec(value);
  if (!match || !Number.isFinite(dayValue(value.slice(0, 10)))) return undefined;
  const millis = Date.parse(value);
  if (!Number.isFinite(millis)) return undefined;
  const remainder = Number((match[1] ?? '').padEnd(9, '0').slice(3));
  return { millis, remainder };
}
function ordering(a: NonNullable<ReturnType<typeof timestamp>>, b: NonNullable<ReturnType<typeof timestamp>>) {
  return a.millis - b.millis || a.remainder - b.remainder;
}
export function verifiedOwnUpcoming(data: unknown, selected: OwnUpcomingTarget, timezone: string): Verified | undefined {
  if (!exactKeys(data, ['schoolId','categoryId','facilityId','from','to','windowTimezone','reservations']) ||
      data.schoolId !== selected.school || data.categoryId !== selected.category || data.facilityId !== selected.facility ||
      data.from !== selected.from || data.to !== selected.to || data.windowTimezone !== timezone ||
      !Array.isArray(data.reservations) || data.reservations.length > 100) return undefined;
  try {
    const format = new Intl.DateTimeFormat('en-CA', { timeZone: timezone, calendar: 'iso8601', numberingSystem: 'latn',
      year: 'numeric', month: '2-digit', day: '2-digit' });
    const reservations: Reservation[] = [];
    const ids = new Set<string>();
    let previous: NonNullable<ReturnType<typeof timestamp>> | undefined;
    let previousId = '';
    for (const row of data.reservations as unknown[]) {
      if (!exactKeys(row, ['id','startsAt','endsAt','timezone','state','revision']) || typeof row.id !== 'string' ||
          !uuid.test(row.id) || ids.has(row.id) || typeof row.startsAt !== 'string' || typeof row.endsAt !== 'string' ||
          typeof row.timezone !== 'string' || !/^[A-Za-z0-9_+:/.-]{1,64}$/.test(row.timezone) ||
          row.state !== 'BOOKED' || row.revision !== 0) return undefined;
      const starts = timestamp(row.startsAt), ends = timestamp(row.endsAt);
      if (!starts || !ends || ordering(starts, ends) >= 0) return undefined;
      const localDay = zonedDay(format, starts.millis);
      if (localDay < selected.from || localDay > selected.to) return undefined;
      const order = previous ? ordering(previous, starts) : -1;
      if (order > 0 || (order === 0 && row.id <= previousId)) return undefined;
      ids.add(row.id); previous = starts; previousId = row.id;
      reservations.push({ id:row.id, startsAt:row.startsAt, endsAt:row.endsAt, timezone:row.timezone, state:row.state, revision:row.revision });
    }
    return { kind:'verified', from:selected.from, to:selected.to, timezone, reservations };
  } catch { return undefined; }
}
