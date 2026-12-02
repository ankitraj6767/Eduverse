const referencePattern = /^RCPT-[0-9A-F]{32}$/u;

function uuid(raw: string) {
  return [raw.slice(0, 8), raw.slice(8, 12), raw.slice(12, 16), raw.slice(16, 20), raw.slice(20)].join('-');
}

export function familyReceiptPoint(reference: string) {
  if (reference.length !== 37 || !referencePattern.test(reference)) return null;
  const key = reference.slice(5).toLowerCase();
  const ordinal = BigInt('0x' + key);
  // Native receipts mint a non-nil opaque UUID. Never replace a nil reference with a page scan.
  if (ordinal === 0n) return null;
  const after = uuid((ordinal - 1n).toString(16).padStart(32, '0'));
  return { id: uuid(key), after, query: new URLSearchParams({ limit: '1', after }).toString() };
}

export function selectFamilyReceiptPoint<T extends { id: string }>(
  point: NonNullable<ReturnType<typeof familyReceiptPoint>>, payments: readonly T[],
) {
  return payments.length === 1 && payments[0].id === point.id ? payments[0] : null;
}

export function completeFamilyReceiptPoint(response: Pick<Response, 'status' | 'headers'>) {
  return response.status === 200 && !response.headers.has('content-range') &&
    /^application\/json(?:\s*;|$)/iu.test(response.headers.get('content-type') ?? '');
}
