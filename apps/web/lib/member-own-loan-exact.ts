const canonicalCursor = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/u;
const exactBodyLimit = 4096;

export function isMemberOwnLoanCursor(value: string) {
  return value.length === 36 && canonicalCursor.test(value);
}

// The native point is bound to the selected own row. No list cursor or sibling fallback.
export function memberOwnLoanPointPath(school: string, target: string): string | null {
  if (!isMemberOwnLoanCursor(school) || !isMemberOwnLoanCursor(target)) return null;
  return '/api/v1/schools/' + school + '/my-library/loans/' + target;
}

const ownLoanFields = ['cursor', 'title', 'author', 'issuedOn', 'dueOn', 'returnedOn'] as const;

function exactLoanRecord(value: unknown, target: string): unknown {
  if (!isMemberOwnLoanCursor(target) || typeof value !== 'object' || value === null || Array.isArray(value) ||
      Object.keys(value).length !== ownLoanFields.length || !ownLoanFields.every((key) => Object.hasOwn(value, key)) ||
      !('cursor' in value) || value.cursor !== target) {
    throw new Error('Unexpected exact library loan record');
  }
  return value;
}

export async function readMemberOwnLoanPoint(response: Response, target: string): Promise<unknown> {
  return exactLoanRecord(await readMemberOwnLoanJson(response), target);
}

export function linkedMemberLoanPointPath(school: string, child: string, target: string): string | null {
  if (![school, child, target].every(isMemberOwnLoanCursor)) return null;
  // PostgreSQL orders loan IDs by UUID bytes. A one-row seek after the
  // immediate predecessor is a bounded point probe, not a page fallback.
  const value = BigInt('0x' + target.replaceAll('-', ''));
  const before = (value - 1n).toString(16).padStart(32, '0');
  const after = value === 0n ? undefined :
    before.slice(0, 8) + '-' + before.slice(8, 12) + '-' + before.slice(12, 16) + '-' + before.slice(16, 20) + '-' + before.slice(20);
  const search = new URLSearchParams({ limit: '1', ...(after ? { after } : {}) });
  return '/api/v1/schools/' + school + '/my-library/loans/children/' + child + '?' + search;
}

export async function readLinkedMemberLoanPoint(response: Response, target: string): Promise<unknown> {
  const rows = await readMemberOwnLoanJson(response);
  if (!Array.isArray(rows) || rows.length > 1) throw new Error('Unexpected linked library loan response');
  if (!rows.length) return null;
  // The next row can be a different loan for this child. Do not expose it.
  return exactLoanRecord(rows[0], target);
}

async function readMemberOwnLoanJson(response: Response): Promise<unknown> {
  if (response.status !== 200 || response.headers.has('content-range') ||
      !/^application\/json(?:\s*;|$)/iu.test(response.headers.get('content-type') ?? '') ||
      response.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store' || !response.body) {
    void response.body?.cancel().catch(() => {});
    throw new Error('Unexpected library loan response');
  }
  const reader = response.body.getReader();
  const decoder = new TextDecoder('utf-8', { fatal: true });
  let bytes = 0;
  let body = '';
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > exactBodyLimit) throw new Error('Oversized library loan response');
      body += decoder.decode(value, { stream: true });
    }
    return JSON.parse(body + decoder.decode()) as unknown;
  } catch (cause) {
    void reader.cancel().catch(() => {});
    throw cause;
  } finally {
    reader.releaseLock();
  }
}
