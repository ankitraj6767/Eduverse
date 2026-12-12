import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { completeFamilyReceiptPoint, familyReceiptPoint, selectFamilyReceiptPoint } from './family-receipt-point';
import { familyReceiptCursor, familyReceiptLedger, FAMILY_RECEIPT_PAGE, receiptsInScope } from './family-receipt-contracts';
import type { familyInvoiceSummarySchema } from './fee-invoice-contracts';

export class IncompleteFamilyReceiptHistoryRead extends Error {
  constructor() { super('Incomplete recorded receipt history'); }
}

export async function familyReceipts(
  token: string, schoolId: string, invoice: z.output<typeof familyInvoiceSummarySchema>, after?: string,
) {
  const scope = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-fee-invoices/' + z.uuid().parse(invoice.id) + '/recorded-payments';
  const query = new URLSearchParams({ limit: String(FAMILY_RECEIPT_PAGE + 1),
    ...(after ? { after: familyReceiptCursor.parse(after) } : {}) });
  const result = await response(scope + '?' + query, token);
  // This history endpoint returns one JSON representation. A merged media
  // header cannot certify an empty ledger, even when the body is parseable.
  if (!completeFamilyReceiptPoint(result) || result.headers.get('content-type')?.includes(',')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteFamilyReceiptHistoryRead();
  }
  const ledger = familyReceiptLedger.parse(await result.json());
  if (!receiptsInScope(ledger, invoice, after)) throw new Error('Unexpected receipts for this invoice or page');
  return ledger;
}

export async function exactFamilyReceipt(
  token: string, schoolId: string, invoice: z.output<typeof familyInvoiceSummarySchema>, reference: string,
) {
  const point = familyReceiptPoint(reference);
  if (!point) return null;
  const path = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-fee-invoices/' + z.uuid().parse(invoice.id) + '/recorded-payments';
  const result = await response(path + '?' + point.query, token);
  if (!completeFamilyReceiptPoint(result) || result.headers.get('content-type')?.includes(',')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete exact recorded receipt response');
  }
  const ledger = familyReceiptLedger.parse(await result.json());
  if (ledger.payments.length > 1 || !receiptsInScope(ledger, invoice, point.after)) {
    throw new Error('Unexpected recorded receipt scope');
  }
  return selectFamilyReceiptPoint(point, ledger.payments);
}
