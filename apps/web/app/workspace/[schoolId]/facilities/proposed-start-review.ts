// A proposed time is input only. No schedule lookup, reservation or stored plan.
type Scope = { category: string; facility: string };
type Capability = { canReadCatalogue: boolean; schoolToday: string; timezone: string };
type Venue = { id: string; categoryId: string; revision: number };
type Context = { scope: Scope; capability(): Promise<Capability>; venue(): Promise<Venue> };
type ReviewAccess = {
  sameOrigin(): Promise<boolean>;
  open(school: string, selection: string): Promise<Context | null>;
  offsets(day: string, minute: string, zone: string): string[];
};
export type ProposedStartResult =
  | { kind: 'checked'; day: string; minute: string; timezone: string; offsets: string[] }
  | { kind: 'denied' | 'invalid' | 'unverified'; message: string };

const denied = (): ProposedStartResult =>
  ({ kind: 'denied', message: 'This exact facility time check is not available.' });
const unverified = (): ProposedStartResult =>
  ({ kind: 'unverified', message: 'The facility or school time could not be verified. Reopen this facility and check again.' });
const invalid = (): ProposedStartResult =>
  ({ kind: 'invalid', message: 'Choose one school-local date within the next 90 days and one time.' });
const offset = /^[+-](?:(?:0\d|1[0-7]):[0-5]\d|18:00)$/;
const DAY = 86_400_000;
function civilDay(raw: unknown): raw is string {
  if (typeof raw !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(raw)) return false;
  const instant = Date.parse(raw + 'T00:00:00Z');
  return Number.isFinite(instant) && new Date(instant).toISOString().slice(0, 10) === raw;
}
export async function reviewProposedStart(raw: unknown, access: ReviewAccess): Promise<ProposedStartResult> {
  try {
    if (!await access.sameOrigin()) return denied();
    if (typeof raw !== 'object' || !raw || Array.isArray(raw) || Object.keys(raw).length !== 6) return invalid();
    const { school, selection, shownRevision, shownZone, day, minute } = raw as Record<string, unknown>;
    if (typeof school !== 'string' || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(school) ||
        typeof selection !== 'string' || selection.length < 80 || selection.length > 4000 ||
        !/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(selection) ||
        typeof shownRevision !== 'number' || !Number.isSafeInteger(shownRevision) || shownRevision < 0 ||
        typeof shownZone !== 'string' || !shownZone || shownZone.length > 128 ||
        !civilDay(day) || typeof minute !== 'string' || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(minute)) return invalid();
    const source = await access.open(school, selection);
    if (!source) return denied();
    const initial = await source.capability();
    if (!initial.canReadCatalogue) return denied();
    if (initial.timezone !== shownZone || !civilDay(initial.schoolToday)) return unverified();
    if (day < initial.schoolToday || Date.parse(day) - Date.parse(initial.schoolToday) > 90 * DAY) return invalid();
    const item = await source.venue();
    if (item.id !== source.scope.facility || item.categoryId !== source.scope.category ||
        item.revision !== shownRevision) return unverified();
    const current = await source.capability();
    if (!current.canReadCatalogue) return denied();
    if (current.timezone !== initial.timezone || current.schoolToday !== initial.schoolToday) return unverified();

    const offsets = access.offsets(day, minute, current.timezone);
    if (offsets.length > 2 || new Set(offsets).size !== offsets.length ||
        offsets.some((value) => !offset.test(value))) return unverified();
    return { kind: 'checked', day, minute, timezone: current.timezone, offsets };
  } catch {
    // Do not return the token, catalogue label, draft input or backend error.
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
