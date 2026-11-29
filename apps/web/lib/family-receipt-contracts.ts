import { z } from 'zod';

export const FAMILY_RECEIPT_PAGE = 24;
export const familyReceiptCursor = z.uuid().refine((value) => value === value.toLowerCase());
const minor = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const payment = z.object({
  id: familyReceiptCursor,
  receiptReference: z.string().regex(/^RCPT-[0-9A-F]{32}$/),
  method: z.enum(['CASH', 'BANK_TRANSFER', 'CHEQUE', 'OTHER']),
  receivedOn: z.iso.date(),
  amountMinor: minor.min(1),
  reversed: z.boolean(),
}).refine(({ id, receiptReference }) => receiptReference === 'RCPT-' + id.replaceAll('-', '').toUpperCase(), {
  path: ['receiptReference'], message: 'Receipt reference must match the recorded payment',
});
const balance = z.object({
  currency: z.string().regex(/^[A-Z]{3}$/),
  currencyMinorDigits: z.number().int().min(0).max(4),
  invoiceMinor: minor,
  recordedMinor: minor,
  remainingMinor: minor,
}).refine((row) => row.remainingMinor === row.invoiceMinor - row.recordedMinor);

export const familyReceiptLedger = z.object({ balance, payments: z.array(payment).max(FAMILY_RECEIPT_PAGE + 1) });
export function receiptsInScope(
  ledger: z.output<typeof familyReceiptLedger>,
  invoice: { currency: string; currencyMinorDigits: number; totalMinor: number },
  after?: string,
) {
  if (ledger.balance.currency !== invoice.currency || ledger.balance.currencyMinorDigits !== invoice.currencyMinorDigits ||
      ledger.balance.invoiceMinor !== invoice.totalMinor) return false;
  let previous = after;
  let pageRecorded = 0n;
  for (const payment of ledger.payments) {
    if ((previous && payment.id <= previous) || payment.amountMinor > ledger.balance.invoiceMinor) return false;
    if (!payment.reversed) pageRecorded += BigInt(payment.amountMinor);
    previous = payment.id;
  }
  const recorded = BigInt(ledger.balance.recordedMinor);
  if (pageRecorded > recorded) return false;
  // A cursor or an extra lookahead row means the total can include receipts outside this page.
  return !!after || ledger.payments.length > FAMILY_RECEIPT_PAGE || pageRecorded === recorded;
}
