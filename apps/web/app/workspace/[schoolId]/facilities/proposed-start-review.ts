// Proposed clock times are input only. No schedule lookup, reservation or stored plan.
type Scope = { category: string; facility: string };
type Capability = { canReadCatalogue: boolean; schoolToday: string; timezone: string };
type Venue = { id: string; categoryId: string; revision: number };
type Context = { scope: Scope; capability(): Promise<Capability>; venue(): Promise<Venue> };
type ReviewAccess = {
  sameOrigin(): Promise<boolean>;
  open(school: string, selection: string): Promise<Context | null>;
  offsets(day: string, minute: string, zone: string): string[];
};
type ReviewFailure = { kind: 'denied' | 'invalid' | 'unverified'; message: string };
export type ProposedStartResult =
  | { kind: 'checked'; day: string; minute: string; timezone: string; offsets: string[] }
  | ReviewFailure;
export type ProposedWindowResult =
  | { kind: 'elapsed'; day: string; minute: string; endMinute: string; timezone: string; elapsedMinutes: number }
  | ReviewFailure;

const denied = (): ReviewFailure =>
  ({ kind: 'denied', message: 'This exact facility time check is not available.' });
const unverified = (): ReviewFailure =>
  ({ kind: 'unverified', message: 'The facility or school time could not be verified. Reopen this facility and check again.' });
const invalid = (message = 'Choose one school-local date within the next 90 days and one time.'): ReviewFailure =>
  ({ kind: 'invalid', message });
const offset = /^[+-](?:(?:0\d|1[0-7]):[0-5]\d|18:00)$/;
const DAY = 86_400_000;
function civilDay(raw: unknown): raw is string {
  if (typeof raw !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(raw)) return false;
  const instant = Date.parse(raw + 'T00:00:00Z');
  return Number.isFinite(instant) && new Date(instant).toISOString().slice(0, 10) === raw;
}
function civilMinute(raw: unknown): raw is string {
  return typeof raw === 'string' && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(raw);
}
type Clock = { kind: 'clock'; day: string; minute: string; endMinute: string | null; timezone: string };

async function verifiedClock(raw: unknown, access: ReviewAccess, window: boolean): Promise<Clock | ReviewFailure> {
  if (!await access.sameOrigin()) return denied();
  const badInput = () => window
    ? invalid('Choose one school-local date within the next 90 days and both times on that date.')
    : invalid();
  if (typeof raw !== 'object' || !raw || Array.isArray(raw) || Object.keys(raw).length !== (window ? 7 : 6)) return badInput();
  const { school, selection, shownRevision, shownZone, day, minute, endMinute } = raw as Record<string, unknown>;
  if (typeof school !== 'string' || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(school) ||
      typeof selection !== 'string' || selection.length < 80 || selection.length > 4000 ||
      !/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(selection) ||
      typeof shownRevision !== 'number' || !Number.isSafeInteger(shownRevision) || shownRevision < 0 ||
      typeof shownZone !== 'string' || !shownZone || shownZone.length > 128 ||
      !civilDay(day) || !civilMinute(minute)) return badInput();
  const end = window && civilMinute(endMinute) ? endMinute : null;
  if (window && end === null) return badInput();
  const source = await access.open(school, selection);
  if (!source) return denied();
  const initial = await source.capability();
  if (!initial.canReadCatalogue) return denied();
  if (initial.timezone !== shownZone || !civilDay(initial.schoolToday)) return unverified();
  if (day < initial.schoolToday || Date.parse(day) - Date.parse(initial.schoolToday) > 90 * DAY) return badInput();
  const item = await source.venue();
  if (item.id !== source.scope.facility || item.categoryId !== source.scope.category ||
      item.revision !== shownRevision) return unverified();
  const current = await source.capability();
  if (!current.canReadCatalogue) return denied();
  if (current.timezone !== initial.timezone || current.schoolToday !== initial.schoolToday) return unverified();
  return { kind: 'clock', day, minute, endMinute: end, timezone: current.timezone };
}

function verifiedOffsets(access: ReviewAccess, clock: Clock, minute: string): string[] | null {
  const offsets = access.offsets(clock.day, minute, clock.timezone);
  if (offsets.length > 2 || new Set(offsets).size !== offsets.length ||
      offsets.some((value) => !offset.test(value))) return null;
  return offsets;
}

export async function reviewProposedStart(raw: unknown, access: ReviewAccess): Promise<ProposedStartResult> {
  try {
    const clock = await verifiedClock(raw, access, false);
    if (clock.kind !== 'clock') return clock;
    const { day, minute, timezone } = clock;
    const offsets = verifiedOffsets(access, clock, minute);
    return offsets === null ? unverified() : { kind: 'checked', day, minute, timezone, offsets };
  } catch {
    // Do not return the token, catalogue label, draft input or backend error.
    return unverified();
  }
}

export async function reviewProposedWindow(raw: unknown, access: ReviewAccess): Promise<ProposedWindowResult> {
  try {
    const clock = await verifiedClock(raw, access, true);
    if (clock.kind !== 'clock') return clock;
    const { day, minute, endMinute, timezone } = clock;
    if (endMinute === null) return unverified();
    const startOffsets = verifiedOffsets(access, clock, minute);
    const endOffsets = verifiedOffsets(access, clock, endMinute);
    if (startOffsets === null || endOffsets === null) return unverified();
    if (!startOffsets.length || !endOffsets.length) {
      return invalid('The start or end time does not occur on this date. Choose another time.');
    }
    if (startOffsets.length !== 1 || endOffsets.length !== 1) {
      return invalid('The start or end time occurs twice on this date. Choose times that each occur once.');
    }
    const start = Date.parse(day + 'T' + minute + ':00' + startOffsets[0]);
    const end = Date.parse(day + 'T' + endMinute + ':00' + endOffsets[0]);
    const elapsedMinutes = (end - start) / 60_000;
    if (!Number.isSafeInteger(elapsedMinutes)) return unverified();
    if (elapsedMinutes <= 0) return invalid('Choose an end time after the start time on this date.');
    return { kind: 'elapsed', day, minute, endMinute, timezone, elapsedMinutes };
  } catch {
    return unverified();
  }
}

export async function readProposedStartJson(res: Response): Promise<unknown> {
  if (res.status !== 200 || res.headers.has('content-range') ||
      res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase() !== 'application/json' ||
      !res.headers.get('cache-control')?.split(',').some((value) => value.trim().toLowerCase() === 'no-store')) {
    void res.body?.cancel().catch(() => {});
    throw new Error('Unverified facility planning source');
  }
  const reader = res.body?.getReader();
  if (!reader) throw new Error('Unverified facility planning source');
  try {
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let bytes = 0, text = '';
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      bytes += next.value.length;
      if (bytes > 4096) throw new Error('Unverified facility planning source');
      text += decoder.decode(next.value, { stream: true });
    }
    return JSON.parse(text + decoder.decode()) as unknown;
  } finally {
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}
