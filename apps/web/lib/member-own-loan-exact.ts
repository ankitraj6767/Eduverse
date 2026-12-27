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
  // Native exact linked-child point: never scan history or a nearby row.
  return '/api/v1/schools/' + school + '/my-library/loans/children/' + child + '/' + target;
}

export async function readLinkedMemberLoanPoint(response: Response, target: string): Promise<unknown> {
  return exactLoanRecord(await readMemberOwnLoanJson(response), target);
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
