const canonicalCursor = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/u;
const exactBodyLimit = 4096;

export function isMemberOwnLoanCursor(value: string) {
  return value.length === 36 && canonicalCursor.test(value);
}

// Native orders by raw unsigned UUID bytes, with a strict greater-than keyset.
// The predecessor is a database cursor, not necessarily an RFC variant UUID.
export function memberOwnLoanQuery(target: string): string | null {
  if (!isMemberOwnLoanCursor(target)) return null;
  const query = new URLSearchParams({ limit: '1' });
  const value = BigInt('0x' + target.replaceAll('-', ''));
  if (value > 0n) {
    const hex = (value - 1n).toString(16).padStart(32, '0');
    query.set('after', [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-'));
  }
  return query.toString();
}

export function exactMemberOwnLoan<T extends { cursor: string }>(target: string, rows: readonly T[]): T | null {
  return isMemberOwnLoanCursor(target) && rows.length === 1 && rows[0].cursor === target ? rows[0] : null;
}

export async function readMemberOwnLoanJson(response: Response): Promise<unknown> {
  if (response.status !== 200 || response.headers.has('content-range') ||
      !/^application\/json(?:\s*;|$)/iu.test(response.headers.get('content-type') ?? '') || !response.body) {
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
