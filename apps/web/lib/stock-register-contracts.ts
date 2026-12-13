import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const text = (max: number) => z.string().max(max).regex(/^[^\p{Cc}]+$/u).trim().min(1);
const code = z.string().trim().regex(/^[A-Z0-9][A-Z0-9._-]{0,39}$/);
// Same edge whitespace as String.strip() in the native stock-code decoder.
const stockCodeEdgeWhitespace = /^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+(?![\s\S])/gu;
const stockWireCode = z.string().regex(/^[A-Z0-9][A-Z0-9._-]{0,39}(?![\s\S])/);
export const stockCodeLookupInput = z.string().max(40)
  .transform(value => value.replace(stockCodeEdgeWhitespace, ''))
  .pipe(z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}(?![\s\S])/))
  .transform(value => value.toUpperCase());
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const changedRevision = revision.min(1);
const futureRevision = revision.max(Number.MAX_SAFE_INTEGER - 1);
const amount = z.number().int().min(1).max(1_000_000);
const quantity = z.number().int().min(0).max(1_000_000_000);
const direction = z.enum(['RECEIPT', 'USED']);
const opaque = z.string().min(80).max(3600).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const day = z.iso.date().refine((value) => value >= '0001-01-01' && value <= '9999-12-31');
const newItem = {
  code: z.string().max(40).trim().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/).transform((value) => value.toUpperCase()),
  label: text(120), unitLabel: text(32),
};
const target = { item: id, expectedRevision: futureRevision };
const readReceipt = { id, active: z.boolean(), revision };

export const STOCK_REGISTER_PAGE = 24;
export const stockCapability = z.object({ canRead: z.boolean(), canManage: z.boolean() });
export const stockItemReceipt = z.object(readReceipt);
export const stockItem = z.object({ ...readReceipt, code, label: text(120), unitLabel: text(32), quantity })
  .refine(({ active, quantity: balance }) => active || balance === 0);
export const exactStockCodeItem = z.strictObject({ ...readReceipt, code: stockWireCode, label: text(120), unitLabel: text(32), quantity })
  .refine(({ active, quantity: balance }) => active || balance === 0);
export const stockMovementReceipt = z.object({ id, itemRevision: changedRevision });
export const stockMovement = z.object({
  id, itemRevision: changedRevision, direction, amount, previousQuantity: quantity, resultingQuantity: quantity,
  movedOn: day, movedAt: z.iso.datetime({ offset: true }),
}).refine((item) => item.resultingQuantity === item.previousQuantity + (item.direction === 'RECEIPT' ? item.amount : -item.amount));
export const stockDraft = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('create'), ...newItem }),
  z.strictObject({ kind: z.literal('rename'), ...target, label: text(120) }),
  z.strictObject({ kind: z.literal('retire'), ...target }),
  z.strictObject({ kind: z.literal('movement'), ...target, direction, amount }),
]);
export const stockReview = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('create'), ...newItem }),
  z.object({ kind: z.literal('rename'), ...target, label: text(120) }),
  z.object({ kind: z.literal('retire'), ...target }),
  z.object({ kind: z.literal('movement'), ...target, direction, amount, operationId: id, knownReceiptBalance: quantity.optional() }),
]);
export const stockReviewInput = z.strictObject({ school: id, draft: stockDraft, exact: opaque.optional() });
export const stockConfirmation = z.strictObject({ school: id, selection: opaque, confirmed: z.literal(true) });
export const stockRegisterSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('list'), after: id.optional() }),
  z.object({ kind: z.literal('item'), item: id }),
  z.strictObject({ kind: z.literal('code-item'), item: id }),
  z.strictObject({ kind: z.literal('receive'), ...target }),
  z.object({ kind: z.literal('ledger'), item: id, after: revision.optional() }),
  z.strictObject({ kind: z.literal('movement-receipt'), item: id, movement: id, itemRevision: changedRevision, direction, amount }),
  z.strictObject({
    kind: z.literal('history-movement'), item: id, movement: id, itemRevision: changedRevision,
    direction, amount, historyAfter: revision.optional(),
  }).refine(({ historyAfter, itemRevision }) => historyAfter === undefined || historyAfter < itemRevision),
  z.object({ kind: z.literal('write'), mode: z.enum(['create', 'known']) }),
  z.object({ kind: z.literal('exact'), ...target }),
  z.object({ kind: z.literal('review'), value: stockReview }),
]);
export const stockRegisterQuery = z.strictObject({ selection: opaque.optional() });
export type StockDraft = z.output<typeof stockDraft>;
export type StockReview = z.output<typeof stockReview>;
export type StockRegisterChoice = z.output<typeof stockRegisterSelection>;
export type StockReceipt = z.output<typeof stockItemReceipt> | z.output<typeof stockMovementReceipt>;
export type StockItem = z.output<typeof stockItem>;
export type StockMovement = z.output<typeof stockMovement>;
export type StockMovementBalance = { before: number; after: number; unitLabel: string };

export function projectStockMovement(item: Pick<StockItem, 'quantity' | 'unitLabel'>, draft: Extract<StockDraft, { kind: 'movement' }>): StockMovementBalance | null {
  const after = quantity.safeParse(item.quantity + (draft.direction === 'RECEIPT' ? draft.amount : -draft.amount));
  return after.success ? { before: item.quantity, after: after.data, unitLabel: item.unitLabel } : null;
}

export function stockRegisterUrl(school: string, selection?: string) {
  const base = '/workspace/' + school + '/inventory-stock';
  return selection ? base + '?' + new URLSearchParams({ selection }) : base;
}
export function exactInteger(input: string, minimum: number, maximum: number): number | undefined {
  if (!/^(0|[1-9][0-9]{0,15})$/.test(input)) return undefined;
  const value = Number(input);
  return Number.isSafeInteger(value) && value >= minimum && value <= maximum ? value : undefined;
}
export function orderedStockItems(rows: { id: string }[], after?: string) {
  return rows.every(({ id }) => {
    if (after && id <= after) return false;
    after = id;
    return true;
  });
}
export function orderedStockLedger(rows: StockMovement[], after = 0) {
  const ids = new Set<string>();
  return rows.every(({ itemRevision, id }) => {
    if (itemRevision <= after || ids.has(id)) return false;
    after = itemRevision;
    ids.add(id);
    return true;
  });
}
export const stockChangeLabels = { create: 'Create item', rename: 'Change item label', retire: 'Permanently retire item', movement: 'Record stock movement' } as const;
export const stockDirectionLabels = { RECEIPT: 'Receipt', USED: 'Use' } as const;
