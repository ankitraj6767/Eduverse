import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  STOCK_REGISTER_PAGE, orderedStockItems, orderedStockLedger, stockCapability, stockItem, stockItemReceipt,
  stockMovement, stockMovementReceipt, type StockReview,
} from './stock-register-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/inventory/stock';
const itemPath = (school: string, item: string) => root(school) + '/items/' + z.uuid().parse(item);
function page(path: string, after?: string) {
  return path + '?' + new URLSearchParams({ limit: String(STOCK_REGISTER_PAGE + 1), ...(after ? { after } : {}) });
}
export async function getStockCapability(token: string, school: string) {
  return stockCapability.parse(await (await response(root(school) + '/capabilities', token)).json());
}
export async function getStockItems(token: string, school: string, after?: string) {
  const rows = z.array(stockItem).max(STOCK_REGISTER_PAGE + 1).parse(await (await response(page(root(school) + '/items', after), token)).json());
  if (!orderedStockItems(rows, after)) throw new Error('Unexpected private stock page');
  return rows;
}
export async function getStockItem(token: string, school: string, reference: string) {
  const item = stockItem.parse(await (await response(itemPath(school, reference), token)).json());
  if (item.id !== reference) throw new Error('Unexpected private stock item');
  return item;
}
export async function getStockLedger(token: string, school: string, item: string, after = 0) {
  const rows = z.array(stockMovement).max(STOCK_REGISTER_PAGE + 1)
    .parse(await (await response(page(itemPath(school, item) + '/movements', String(after)), token)).json());
  if (!orderedStockLedger(rows, after)) throw new Error('Unexpected private stock ledger');
  return rows;
}
export async function submitStockReview(token: string, school: string, review: StockReview) {
  if (review.kind === 'create') {
    const reply = await response(root(school) + '/items', token,
      { code: review.code, label: review.label, unitLabel: review.unitLabel }, 'POST');
    const item = stockItemReceipt.parse(await reply.json());
    if (reply.status !== 201 || !item.active || item.revision !== 0) throw new Error('Unexpected item receipt');
    return { item: item.id, revision: item.revision };
  }
  const path = itemPath(school, review.item);
  const expectedRevision = review.expectedRevision;
  if (review.kind === 'movement') {
    const reply = await response(path + '/movements', token,
      { direction: review.direction, amount: review.amount, expectedRevision, operationId: review.operationId }, 'POST');
    const receipt = stockMovementReceipt.parse(await reply.json());
    if (![200, 201].includes(reply.status) || receipt.itemRevision !== expectedRevision + 1) throw new Error('Unexpected stock movement receipt');
    return { item: review.item, revision: receipt.itemRevision };
  }
  const reply = await response(path + (review.kind === 'retire' ? '/retirement' : '/label'), token,
    review.kind === 'retire' ? { expectedRevision } : { label: review.label, expectedRevision }, 'PUT');
  const receipt = stockItemReceipt.parse(await reply.json());
  if (reply.status !== 200 || receipt.id !== review.item || receipt.revision !== expectedRevision + 1 ||
      receipt.active !== (review.kind === 'rename')) throw new Error('Unexpected exact stock item receipt');
  return { item: receipt.id, revision: receipt.revision };
}
