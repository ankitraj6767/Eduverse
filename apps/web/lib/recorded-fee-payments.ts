import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  RECORDED_PAYMENT_PAGE, type NewRecordedFeePayment, recordedFeeLedgerSchema, recordedFeeReceiptSchema,
} from './recorded-fee-payment-contracts';

const staffPath = (school: string, invoice: string) => '/api/v1/schools/' + z.uuid().parse(school) +
  '/fee-invoices/' + z.uuid().parse(invoice) + '/recorded-payments';

export async function staffRecordedFeeLedger(token: string, school: string, invoice: string, after?: string) {
  const query = new URLSearchParams({limit: String(RECORDED_PAYMENT_PAGE + 1)});
  if (after) query.set('after', z.uuid().parse(after));
  return recordedFeeLedgerSchema.parse(await (await response(staffPath(school, invoice) + '?' + query, token)).json());
}
export async function recordOfflineFee(token: string, school: string, invoice: string, payment: NewRecordedFeePayment) {
  const result = await response(staffPath(school, invoice), token, payment, 'POST');
  if (result.status !== 200 && result.status !== 201) throw new Error('Unexpected payment response');
  const receipt = recordedFeeReceiptSchema.parse(await result.json());
  if (receipt.method !== payment.method || receipt.amountMinor !== payment.amountMinor || receipt.receivedOn !== payment.receivedOn)
    throw new Error('Receipt does not match the exact submission');
  return { receipt, fresh: result.status === 201 };
}
export async function reverseRecordedFee(token: string, school: string, invoice: string, payment: string, reason: string) {
  const result = await response(staffPath(school, invoice) + '/' + z.uuid().parse(payment) + '/reverse', token, {reason}, 'PUT');
  const receipt = recordedFeeReceiptSchema.parse(await result.json());
  if (result.status !== 200 || receipt.id !== payment || !receipt.reversed) throw new Error('Exact reversal not confirmed');
  return receipt;
}
