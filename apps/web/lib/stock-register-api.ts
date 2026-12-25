import 'server-only';
import { z } from 'zod';
import { memberships, response } from './api';
import {
  STOCK_REGISTER_PAGE, exactStockCodeItem, stockCodeLookupInput, orderedStockItems, orderedStockLedger, stockCapability, stockItem, stockItemReceipt,
  stockMovement, stockMovementReceipt, type StockRegisterChoice, type StockReview,
} from './stock-register-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/inventory/stock';
const itemPath = (school: string, item: string) => root(school) + '/items/' + z.uuid().parse(item);
function page(path: string, after?: string) {
  return path + '?' + new URLSearchParams({ limit: String(STOCK_REGISTER_PAGE + 1), ...(after ? { after } : {}) });
}
export async function getStockCapability(token: string, school: string, requireComplete = false) {
  const reply = await response(root(school) + '/capabilities', token);
  if (requireComplete && (reply.status !== 200 || reply.headers.has('Content-Range'))) {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Unverified stock authority');
  }
  return stockCapability.parse(await reply.json());
}
export async function getStockItems(token: string, school: string, after?: string, requireComplete = false) {
  const reply = await response(page(root(school) + '/items', after), token);
  if (requireComplete && (reply.status !== 200 || reply.headers.has('Content-Range'))) {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Incomplete private stock page');
  }
  const rows = z.array(stockItem).max(STOCK_REGISTER_PAGE + 1).parse(await reply.json());
  if (!orderedStockItems(rows, after)) throw new Error('Unexpected private stock page');
  return rows;
}
export async function getStockItem(token: string, school: string, reference: string, requireComplete = false) {
  const reply = await response(itemPath(school, reference), token);
  if (requireComplete && (reply.status !== 200 || reply.headers.has('Content-Range'))) {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Incomplete private stock item');
  }
  const item = stockItem.parse(await reply.json());
  if (item.id !== reference) throw new Error('Unexpected private stock item');
  return item;
}
export class StockCodeLookupUnavailable extends Error {}
async function wholePrivateStockCodeJson(reply: Response, expectedStatus = 200): Promise<unknown> {
  const unavailable = () => new StockCodeLookupUnavailable('Exact stock item could not be verified');
  if (reply.status !== expectedStatus || reply.redirected || !reply.body || reply.headers.has('Content-Range') ||
      reply.headers.get('Cache-Control')?.trim().toLowerCase() !== 'no-store' ||
      reply.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw unavailable();
  }
  const maximum = 4096;
  const reader = reply.body.getReader();
  const bytes = new Uint8Array(maximum);
  let offset = 0;
  try {
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      if (next.value.byteLength > maximum - offset) throw unavailable();
      bytes.set(next.value, offset);
      offset += next.value.byteLength;
    }
    return JSON.parse(new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes.subarray(0, offset)));
  } catch {
    void reader.cancel().catch(() => {});
    throw unavailable();
  } finally {
    reader.releaseLock();
  }
}
export async function getStockCodeLookupCapability(token: string, school: string) {
  return stockCapability.parse(await wholePrivateStockCodeJson(await response(root(school) + '/capabilities', token)));
}
export async function canReceiveKnownStock(token: string, school: string) {
  const member = (await memberships(token)).find(({ id }) => id === school);
  if (!member?.permissions.includes('inventory.stock.read') ||
      !member.permissions.includes('inventory.stock.manage')) return false;
  const { canRead, canManage } = await getStockCodeLookupCapability(token, school);
  return canRead && canManage;
}
// The observation is a read-only exact point. Use a deliberately narrow wire
// grammar rather than JSON.parse alone, which silently collapses duplicate keys.
async function strictObservationWire(reply: Response) {
  const unavailable = () => new StockMovementReadUnavailable();
  const media = reply.headers.get('Content-Type') ?? '';
  if (reply.status !== 200 || reply.redirected || !reply.body || reply.headers.has('Content-Range') ||
      reply.headers.get('Cache-Control')?.trim().toLowerCase() !== 'no-store' ||
      !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:"utf-8"|utf-8))?$/i.test(media.trim())) {
    void reply.body?.cancel().catch(() => {});
    throw unavailable();
  }
  const bytes = new Uint8Array(4096);
  const reader = reply.body.getReader();
  let offset = 0;
  try {
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      if (next.value.byteLength > bytes.length - offset) throw unavailable();
      bytes.set(next.value, offset);
      offset += next.value.byteLength;
    }
    return new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes.subarray(0, offset));
  } catch {
    void reader.cancel().catch(() => {});
    throw unavailable();
  } finally {
    bytes.fill(0);
    reader.releaseLock();
  }
}
const observationSpace = '[ \\t\\r\\n]*';
const exactPair = (one: string, two: string) => new RegExp(
  '^' + observationSpace + '\\{' + observationSpace + '(?:' + one + observationSpace + ',' + observationSpace + two +
  '|' + two + observationSpace + ',' + observationSpace + one + ')' + observationSpace + '\\}' + observationSpace + '(?![\\s\\S])');
const observationCapabilityWire = exactPair(
  '"canRead"' + observationSpace + ':' + observationSpace + '(?:true|false)',
  '"canManage"' + observationSpace + ':' + observationSpace + '(?:true|false)');
const observationReceiptWire = exactPair(
  '"id"' + observationSpace + ':' + observationSpace + '"[0-9a-f-]{36}"',
  '"itemRevision"' + observationSpace + ':' + observationSpace + '[1-9][0-9]{0,15}');

export async function canObserveRecordedStock(token: string, school: string) {
  const members = (await memberships(token, { requireCompleteResponse: true })).filter(({ id }) => id === school);
  if (members.length !== 1 || !members[0].permissions.includes('inventory.stock.manage')) return false;
  const raw = await strictObservationWire(await response(root(school) + '/capabilities', token));
  if (!observationCapabilityWire.test(raw)) throw new StockMovementReadUnavailable();
  return stockCapability.strict().parse(JSON.parse(raw)).canManage;
}
export async function observeRecordedStockMovement(token: string, school: string,
    review: Extract<StockReview, { kind: 'movement' }>) {
  const { direction, amount, expectedRevision, operationId } = review;
  const reply = await response(itemPath(school, review.item) + '/movements/recorded-observation', token,
    { direction, amount, expectedRevision, operationId }, 'POST');
  const raw = await strictObservationWire(reply);
  if (!observationReceiptWire.test(raw)) throw new StockMovementReadUnavailable();
  const receipt = stockMovementReceipt.strict().parse(JSON.parse(raw));
  if (receipt.itemRevision !== expectedRevision + 1) throw new StockMovementReadUnavailable();
  return receipt;
}
export async function getExactStockCodeItem(token: string, school: string, code: string) {
  const expected = stockCodeLookupInput.parse(code);
  const row = exactStockCodeItem.parse(await wholePrivateStockCodeJson(
    await response(root(school) + '/code-lookup', token, { code: expected }, 'POST')));
  if (row.code !== expected) throw new StockCodeLookupUnavailable();
  return row;
}
export async function getVerifiedStockCodeDetail(token: string, school: string, id: string) {
  const row = exactStockCodeItem.parse(await wholePrivateStockCodeJson(await response(itemPath(school, id), token)));
  if (row.id !== id) throw new StockCodeLookupUnavailable();
  return row;
}
export class StockMovementReadUnavailable extends Error {}
function requireCompleteMovementRead(reply: Response) {
  if (reply.status !== 200 || reply.headers.has('Content-Range') ||
      !reply.headers.get('Cache-Control')?.toLowerCase().split(',').some(part => part.trim() === 'no-store') ||
      reply.headers.get('Content-Type')?.split(';')[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new StockMovementReadUnavailable();
  }
}
export async function getStockLedger(token: string, school: string, item: string, after = 0) {
  const reply = await response(page(itemPath(school, item) + '/movements', String(after)), token);
  requireCompleteMovementRead(reply);
  const rows = z.array(stockMovement).max(STOCK_REGISTER_PAGE + 1).safeParse(await reply.json().catch(() => null));
  if (!rows.success || !orderedStockLedger(rows.data, after)) throw new StockMovementReadUnavailable();
  return rows.data;
}
export async function getExactStockMovement(
  token: string, school: string, choice: Extract<StockRegisterChoice, { kind: 'movement-receipt' | 'history-movement' }>,
) {
  const params = new URLSearchParams({ limit: '1', after: String(choice.itemRevision - 1) });
  const reply = await response(itemPath(school, choice.item) + '/movements?' + params, token);
  requireCompleteMovementRead(reply);
  const rows = z.array(stockMovement).max(1).safeParse(await reply.json().catch(() => null));
  if (!rows.success || !orderedStockLedger(rows.data, choice.itemRevision - 1)) throw new StockMovementReadUnavailable();
  const row = rows.data[0];
  if (!row || row.itemRevision !== choice.itemRevision || row.id !== choice.movement) return null;
  if (row.direction !== choice.direction || row.amount !== choice.amount) throw new StockMovementReadUnavailable();
  return row;
}

function requireExactStockReceipt(reply: Response, expected: readonly number[]) {
  const media = reply.headers.get('Content-Type') ?? '';
  if (!expected.includes(reply.status) || reply.redirected || reply.headers.has('Content-Range') ||
      !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:"utf-8"|utf-8))?$/i.test(media.trim())) {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Incomplete stock change receipt');
  }
}

export async function verifyKnownStockReceipt(token: string, school: string, review: Extract<StockReview, { kind: 'movement' }>,
    movement: string) {
  const after = String(review.expectedRevision);
  const params = new URLSearchParams({ limit: '1', after });
  const reply = await response(itemPath(school, review.item) + '/movements?' + params, token);
  const [row] = z.tuple([stockMovement]).parse(await wholePrivateStockCodeJson(reply));
  return row.id === movement && row.itemRevision === review.expectedRevision + 1 &&
    row.direction === 'RECEIPT' && row.amount === review.amount && row.previousQuantity === review.knownReceiptBalance;
}

export async function submitStockReview(token: string, school: string, review: StockReview) {
  if (review.kind === 'create') {
    const reply = await response(root(school) + '/items', token,
      { code: review.code, label: review.label, unitLabel: review.unitLabel }, 'POST');
    requireExactStockReceipt(reply, [201]);
    const item = stockItemReceipt.parse(await reply.json());
    if (!item.active || item.revision !== 0) throw new Error('Unexpected item receipt');
    return { item: item.id, revision: item.revision };
  }
  const path = itemPath(school, review.item);
  const expectedRevision = review.expectedRevision;
  if (review.kind === 'movement') {
    const reply = await response(path + '/movements', token,
      { direction: review.direction, amount: review.amount, expectedRevision, operationId: review.operationId }, 'POST');
    requireExactStockReceipt(reply, [200, 201]);
    const receipt = review.knownReceiptBalance === undefined
      ? stockMovementReceipt.parse(await reply.json())
      : stockMovementReceipt.strict().parse(await wholePrivateStockCodeJson(reply, reply.status));
    if (receipt.itemRevision !== expectedRevision + 1) throw new Error('Unexpected stock movement receipt');
    return { item: review.item, revision: receipt.itemRevision, movement: receipt.id };
  }
  const reply = await response(path + (review.kind === 'retire' ? '/retirement' : '/label'), token,
    review.kind === 'retire' ? { expectedRevision } : { label: review.label, expectedRevision }, 'PUT');
  requireExactStockReceipt(reply, [200]);
  const receipt = stockItemReceipt.parse(await reply.json());
  if (receipt.id !== review.item || receipt.revision !== expectedRevision + 1 ||
      receipt.active !== (review.kind === 'rename')) throw new Error('Unexpected exact stock item receipt');
  return { item: receipt.id, revision: receipt.revision };
}
