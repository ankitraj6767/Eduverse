import { facilityDay, facilityInstant, facilityMinute } from './facility-contracts.ts';

const DAY = 86_400_000;
const MINUTE = 60_000;
export function shiftFacilityDay(day: string, count: number) {
  const time = Math.max(Date.parse('0001-01-01'), Math.min(Date.parse('9999-12-31'), Date.parse(day) + count * DAY));
  return new Date(time).toISOString().slice(0, 10);
}
export function facilityScheduleBounds(today: string) {
  return { min: shiftFacilityDay(today, -30), max: shiftFacilityDay(today, 90) };
}
export function validFacilitySchedule(today: string, from: string, to: string) {
  const { min, max } = facilityScheduleBounds(today);
  return from >= min && from <= to && to <= max && Date.parse(to) - Date.parse(from) <= 30 * DAY;
}
const two = (n: number) => String(n).padStart(2, '0');
const offset = (n: number) => (n < 0 ? '-' : '+') + two(Math.floor(Math.abs(n) / 60)) + ':' + two(Math.abs(n) % 60);
function formatter(timeZone: string) {
  return new Intl.DateTimeFormat('en-CA', { timeZone, calendar: 'iso8601', numberingSystem: 'latn',
    year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
  });
}
function parts(format: Intl.DateTimeFormat, instant: number) {
  return Object.fromEntries(format.formatToParts(instant).map(({ type, value }) => [type, value]));
}
function wall(p: Record<string, string>) {
  return p.year.padStart(4, '0') + '-' + p.month + '-' + p.day + 'T' + p.hour + ':' + p.minute + ':' + p.second;
}
/** Enumerate exact minute offsets in the range accepted by Java ZoneOffset. No DST assumption. */
export function validFacilityOffsets(day: string, time: string, zone: string) {
  if (!facilityDay.safeParse(day).success || !facilityMinute.safeParse(time).success) return [];
  const sought = day + 'T' + time + ':00';
  const nominal = Date.parse(sought + 'Z');
  const fmt = formatter(zone);
  const matching: string[] = [];
  for (let minutes = 18 * 60; minutes >= -18 * 60; minutes--) {
    if (wall(parts(fmt, nominal - minutes * MINUTE)) === sought) matching.push(offset(minutes));
  }
  return matching;
}
export function verifyFacilityBooking(startsAt: string, endsAt: string, schoolToday: string, zone: string) {
  if (!facilityInstant.safeParse(startsAt).success || !facilityInstant.safeParse(endsAt).success) return false;
  const fromDay = startsAt.slice(0, 10), toDay = endsAt.slice(0, 10);
  if (fromDay < schoolToday || fromDay > shiftFacilityDay(schoolToday, 90) ||
      (toDay !== fromDay && (toDay !== shiftFacilityDay(fromDay, 1) || endsAt.slice(11, 16) !== '00:00'))) return false;
  const start = Date.parse(startsAt), end = Date.parse(endsAt);
  const elapsed = (end - start) / MINUTE;
  if (!Number.isInteger(elapsed) || elapsed < 15 || elapsed > 480) return false;
  const fmt = formatter(zone);
  return wall(parts(fmt, start)) === startsAt.slice(0, 19) && wall(parts(fmt, end)) === endsAt.slice(0, 19);
}
export function facilityTimeText(instant: string, storedTimeZone: string) {
  const bookedOffset = instant.endsWith('Z') ? '+00:00' : instant.slice(-6);
  return instant.slice(0, 16).replace('T', ' ') + ' UTC' + bookedOffset + ' (' + storedTimeZone + ')';
}
