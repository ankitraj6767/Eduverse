const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const emptyId = '00000000-0000-0000-0000-000000000000';
const keys = ['draftTitles', 'publishedTitles', 'archivedTitles', 'activeCopies', 'retiredCopies'] as const;
type CountKey = typeof keys[number];
export type StaffLibraryInventorySummary = Record<CountKey, number>;
const byteLimit = 512;

export function staffLibraryInventorySummaryApiPath(school: string) {
  if (!uuid.test(school) || school === emptyId) throw new Error('Invalid school inventory selection');
  return '/api/v1/schools/' + school + '/library/inventory-summary';
}

export async function verifiedStaffLibraryInventorySummary(reply: Response): Promise<StaffLibraryInventorySummary | null> {
  const mime = (reply.headers.get('content-type') ?? '').trim();
  const cache = (reply.headers.get('cache-control') ?? '').toLowerCase().split(',').map((part) => part.trim());
  const length = reply.headers.get('content-length');
  if (reply.status !== 200 || reply.headers.has('content-range') ||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime) ||
      !cache.includes('no-store') || cache.some((part) => /^public(?:\s*=|$)/.test(part)) ||
      (length !== null && (!/^[0-9]{1,4}$/.test(length) || Number(length) > byteLimit)) || !reply.body) {
    void reply.body?.cancel().catch(() => {});
    return null;
  }

  const reader = reply.body.getReader();
  const bytes = new Uint8Array(byteLimit);
  let offset = 0;
  let wire: string;
  try {
    while (true) {
      const part = await reader.read();
      if (part.done) break;
      if (part.value.length > byteLimit - offset) {
        void reader.cancel().catch(() => {});
        return null;
      }
      bytes.set(part.value, offset);
      offset += part.value.length;
    }
    if (length !== null && !reply.headers.has('content-encoding') && offset !== Number(length)) return null;
    wire = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes.subarray(0, offset));
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }

  // The native response is a flat object's decimal counters. Check the wire before numeric rounding
  // or duplicate property collapse can make malformed values look like verified counters.
  const object = /^[ \t\r\n]*\{([^{}]*)\}[ \t\r\n]*$/.exec(wire);
  const entries = object?.[1].split(',');
  if (entries?.length !== keys.length) return null;
  const counts = new Map<CountKey, number>();
  for (const entry of entries) {
    const field = /^[ \t\r\n]*"([A-Za-z]+)"[ \t\r\n]*:[ \t\r\n]*(0|[1-9][0-9]*)[ \t\r\n]*$/.exec(entry);
    if (!field) return null;
    const key = keys.find((candidate) => candidate === field[1]);
    const count = Number(field[2]);
    if (!key || counts.has(key) || !Number.isSafeInteger(count)) return null;
    counts.set(key, count);
  }
  return {
    draftTitles: counts.get('draftTitles')!, publishedTitles: counts.get('publishedTitles')!,
    archivedTitles: counts.get('archivedTitles')!, activeCopies: counts.get('activeCopies')!,
    retiredCopies: counts.get('retiredCopies')!,
  };
}
