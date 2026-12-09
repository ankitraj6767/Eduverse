import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { completeFamilyReceiptPoint, familyReceiptPoint, selectFamilyReceiptPoint } from './family-receipt-point';
import { hasBareNoStore } from './private-response-cache';
import {
  RECORDED_PAYMENT_PAGE, type NewRecordedFeePayment, recordedFeeLedgerSchema, recordedFeeReceiptSchema, staffReceiptRowsReconcile,
} from './recorded-fee-payment-contracts';

const staffPath = (school: string, invoice: string) => '/api/v1/schools/' + z.uuid().parse(school) +
  '/fee-invoices/' + z.uuid().parse(invoice) + '/recorded-payments';

export class IncompleteStaffFeeLedgerRead extends Error {
  constructor() { super('Incomplete staff recorded fee ledger'); }
}

export async function staffRecordedFeeLedger(token: string, school: string, invoice: string, after?: string) {
  const query = new URLSearchParams({limit: String(RECORDED_PAYMENT_PAGE + 1)});
  if (after) query.set('after', z.uuid().parse(after));
  const result = await response(staffPath(school, invoice) + '?' + query, token);
  // A shape-valid body can still be an intermediary error or an old private snapshot.
  if (!completeFamilyReceiptPoint(result) || result.headers.get('Content-Type')?.includes(',') ||
      !hasBareNoStore(result.headers.get('Cache-Control'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteStaffFeeLedgerRead();
  }
  return recordedFeeLedgerSchema.parse(await result.json());
}
async function readRecordedFeeMutation(result: Response, acceptedStatuses: readonly number[]) {
  // Be conservative about confirmation, without retrying a write that may have committed.
  if (!acceptedStatuses.includes(result.status) || result.headers.has('Content-Range') ||
      !/^application\/json(?:\s*;|$)/iu.test(result.headers.get('content-type') ?? '')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete recorded fee mutation receipt');
  }
  const receipt = recordedFeeReceiptSchema.parse(await result.json());
  if (receipt.receiptReference !== 'RCPT-' + receipt.id.replaceAll('-', '').toUpperCase())
    throw new Error('Recorded fee receipt reference does not match its payment');
  return receipt;
}

export async function recordOfflineFee(token: string, school: string, invoice: string, payment: NewRecordedFeePayment) {
  const result = await response(staffPath(school, invoice), token, payment, 'POST');
  const receipt = await readRecordedFeeMutation(result, [200, 201]);
  if (receipt.method !== payment.method || receipt.amountMinor !== payment.amountMinor || receipt.receivedOn !== payment.receivedOn)
    throw new Error('Receipt does not match the exact submission');
  return { receipt, fresh: result.status === 201 };
}
export async function reverseRecordedFee(token: string, school: string, invoice: string, payment: string, reason: string) {
  const result = await response(staffPath(school, invoice) + '/' + z.uuid().parse(payment) + '/reverse', token, {reason}, 'PUT');
  const receipt = await readRecordedFeeMutation(result, [200]);
  if (receipt.id !== payment || !receipt.reversed) throw new Error('Exact reversal not confirmed');
  return receipt;
}

export class IncompleteStaffFeeReceiptRead extends Error {
  constructor() { super('Incomplete exact recorded fee receipt'); }
}

export async function staffRecordedFeeReceipt(token: string, school: string, invoice: string, reference: string) {
  // Same PostgreSQL UUID keyset as the ordinary issued staff/family ledger.
  // The predecessor is an internal cursor, not a caller-supplied selector.
  const point = familyReceiptPoint(reference);
  if (!point) return null;
  const result = await response(staffPath(school, invoice) + '?' + point.query, token);
  if (!completeFamilyReceiptPoint(result) ||
      !result.headers.get('Cache-Control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store')) {
    await result.body?.cancel().catch(() => {});
    throw new IncompleteStaffFeeReceiptRead();
  }
  const parsed = recordedFeeLedgerSchema.safeParse(await result.json().catch(() => null));
  if (!parsed.success || parsed.data.payments.length > 1 || !staffReceiptRowsReconcile(parsed.data, point.after))
    throw new IncompleteStaffFeeReceiptRead();
  const receipt = selectFamilyReceiptPoint(point, parsed.data.payments);
  return receipt ? {receipt, balance: parsed.data.balance} : null;
}
