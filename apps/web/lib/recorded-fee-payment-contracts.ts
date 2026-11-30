import { z } from 'zod';

export const RECORD_FEE_PAYMENT = 'fees.payments.record';
export const REVERSE_FEE_PAYMENT = 'fees.payments.reverse';
export const RECORDED_PAYMENT_PAGE = 20;
const minor = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const clock = z.iso.datetime({ offset: true });
const isoDate = z.iso.date();
const currencyCode = z.string().regex(/^[A-Z]{3}$/);
const digits = z.number().int().min(0).max(3);

export const recordedFeeMethod = z.enum(['CASH', 'BANK_TRANSFER', 'CHEQUE', 'OTHER']);
export const recordedFeeMethodLabels = { CASH: 'Cash', BANK_TRANSFER: 'Bank transfer', CHEQUE: 'Cheque', OTHER: 'Other' };
const receiptBase = z.object({
  id: z.uuid(), receiptReference: z.string().regex(/^RCPT-[0-9A-F]{32}$/),
  method: recordedFeeMethod, receivedOn: isoDate, amountMinor: minor.min(1), createdAt: clock,
});
export const recordedFeeReceiptSchema = z.discriminatedUnion('reversed', [
  receiptBase.extend({ reversed: z.literal(false), reversedAt: z.null() }),
  receiptBase.extend({ reversed: z.literal(true), reversedAt: clock }),
]);
export const recordedFeeLedgerSchema = z.object({
  balance: z.object({ currency: currencyCode, currencyMinorDigits: digits, invoiceMinor: minor.min(1),
    recordedMinor: minor, remainingMinor: minor }).refine(({invoiceMinor, recordedMinor, remainingMinor}) =>
      recordedMinor <= invoiceMinor && invoiceMinor - recordedMinor === remainingMinor),
  payments: z.array(recordedFeeReceiptSchema).max(RECORDED_PAYMENT_PAGE + 1),
});
export const newRecordedFeePayment = z.object({
  operationId: z.uuid({version: 'v4'}), method: recordedFeeMethod, amountMinor: minor.min(1), receivedOn: isoDate,
});
export type NewRecordedFeePayment = z.output<typeof newRecordedFeePayment>;
export const recordPaymentFields = z.object({
  method: recordedFeeMethod, amount: z.string().trim().min(1).max(24), receivedOn: isoDate,
  confirmed: z.literal('yes'),
});
export const reversalFields = z.object({
  reason: z.string().trim().min(1).max(300).regex(/^[^\p{Cc}\p{Cf}]+$/u), confirmed: z.literal('yes'),
});
export type RecordedFeeReceipt = z.output<typeof recordedFeeReceiptSchema>;

// The same invoice lock covers the ledger balance and ordered receipt query.
// A partial page cannot prove whole-invoice equality; the lookahead still counts.
export function staffReceiptRowsReconcile({ balance, payments }: z.output<typeof recordedFeeLedgerSchema>, after?: string) {
  let previous = after?.toLowerCase();
  let pageActive = 0n;
  for (const receipt of payments) {
    const id = receipt.id.toLowerCase();
    // The exact displayed reference is derived from the receipt ID by the server.
    if (receipt.receiptReference !== 'RCPT-' + id.replaceAll('-', '').toUpperCase() ||
        (previous && id <= previous) || receipt.amountMinor > balance.invoiceMinor) return false;
    if (!receipt.reversed) pageActive += BigInt(receipt.amountMinor);
    previous = id;
  }
  const recorded = BigInt(balance.recordedMinor);
  return pageActive <= recorded &&
    (after !== undefined || payments.length > RECORDED_PAYMENT_PAGE || pageActive === recorded);
}


export function exactRecordedMinor(amount: string, precision: number) {
  const raw = amount.trim();
  if (!digits.safeParse(precision).success || raw.length > 24 || !/^\d+(?:\.\d+)?$/.test(raw)) return undefined;
  const [whole, fraction = ''] = raw.split('.');
  if (fraction.length > precision) return undefined;
  const exact = BigInt(whole) * 10n ** BigInt(precision) + BigInt(fraction.padEnd(precision, '0') || '0');
  return exact > 0n && exact <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(exact) : undefined;
}
export function operationForRecording(storage: Pick<Storage, 'getItem' | 'setItem'>, key: string, create: () => string) {
  const pending = storage.getItem(key);
  if (pending !== null) {
    if (!z.uuid({version: 'v4'}).safeParse(pending).success) throw new Error('Invalid pending operation');
    return pending;
  }
  const fresh = z.uuid({version: 'v4'}).parse(create());
  storage.setItem(key, fresh);
  if (storage.getItem(key) !== fresh) throw new Error('Cannot retain pending operation');
  return fresh;
}
