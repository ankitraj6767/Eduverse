import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { familyReceiptCursor, familyReceiptLedger, FAMILY_RECEIPT_PAGE, receiptsInScope } from './family-receipt-contracts';
import type { familyInvoiceSummarySchema } from './fee-invoice-contracts';

export async function familyReceipts(
  token: string, schoolId: string, invoice: z.output<typeof familyInvoiceSummarySchema>, after?: string,
) {
  const scope = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-fee-invoices/' + z.uuid().parse(invoice.id) + '/recorded-payments';
  const query = new URLSearchParams({ limit: String(FAMILY_RECEIPT_PAGE + 1),
    ...(after ? { after: familyReceiptCursor.parse(after) } : {}) });
  const ledger = familyReceiptLedger.parse(await (await response(scope + '?' + query, token)).json());
  if (!receiptsInScope(ledger, invoice, after)) throw new Error('Unexpected receipts for this invoice or page');
  return ledger;
}
