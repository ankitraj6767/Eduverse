const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
type Target = { school: string; category: string; facility: string; reservation: string };
export function ownCancellationPath({school, category, facility, reservation}: Target) {
  if (![school, category, facility, reservation].every(id => typeof id === 'string' && uuid.test(id)))
    throw new Error('Invalid facility references');
  return '/api/v1/schools/' + school + '/facilities/categories/' + category + '/items/' + facility +
    '/reservations/' + reservation + '/own-cancellation';
}
// The receipt and its two authority observations must all be complete private JSON.
export async function readOwnCancellationPrivateJson(result: Response): Promise<unknown> {
  if (result.status !== 200 || result.headers.has('content-range') || !result.body ||
      result.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store' ||
      result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  const reader = result.body.getReader();
  try {
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let length = 0, text = '';
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      length += value.byteLength;
      if (length > 512) return null;
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode()) as unknown;
  } catch { return null; }
  finally { await reader.cancel().catch(() => {}); reader.releaseLock(); }
}
export async function recordedOwnCancellation(result: Response, target: string): Promise<boolean> {
  const data = await readOwnCancellationPrivateJson(result);
  return !!data && typeof data === 'object' && !Array.isArray(data) &&
    Object.keys(data).length === 3 && 'id' in data && uuid.test(target) && data.id === target &&
    'state' in data && data.state === 'CANCELLED' && 'revision' in data && data.revision === 1;
}
