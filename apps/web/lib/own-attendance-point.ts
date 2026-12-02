const civilDay = /^[1-9][0-9]{3}-[0-9]{2}-[0-9]{2}$/u;
const yearId = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/u;

export function ownAttendancePoint(date: string, year: string) {
  if (date.length !== 10 || !civilDay.test(date) || date < '1900-01-01' ||
      year.length !== 36 || !yearId.test(year)) return null;
  const parsed = new Date(date + 'T00:00:00.000Z');
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== date) return null;
  const key = BigInt('0x' + year.replaceAll('-', ''));
  const query = new URLSearchParams({ from: date, to: date, limit: '1' });
  if (key < 0xffffffffffffffffffffffffffffffffn) {
    // The native query selects tuples strictly BELOW the descending key.
    // The adjacent unsigned UUID may not be a standard variant; it is a cursor only.
    const next = (key + 1n).toString(16).padStart(32, '0');
    query.set('after', date + '~' +
      [next.slice(0, 8), next.slice(8, 12), next.slice(12, 16), next.slice(16, 20), next.slice(20)].join('-'));
  }
  return { date, key: date + '~' + year, query: query.toString() };
}

export function selectOwnAttendancePoint<T extends { date: string; cursor: string }>(
  point: NonNullable<ReturnType<typeof ownAttendancePoint>>, rows: readonly T[],
) {
  return rows.length === 1 && rows[0].date === point.date && rows[0].cursor === point.key ? rows[0] : null;
}

export function isCompleteAttendancePoint(status: number, headers: Headers) {
  return status === 200 && !headers.has('content-range') &&
    /^application\/json(?:\s*;|$)/iu.test(headers.get('content-type') ?? '');
}
