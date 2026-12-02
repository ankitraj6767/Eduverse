'use server';

import { revalidatePath } from 'next/cache';
import { ApiError } from '../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import {
  exactRecordedMinor, newRecordedFeePayment, recordPaymentFields, reversalFields,
} from '../../../../../../../lib/recorded-fee-payment-contracts';
import { recordOfflineFee, reverseRecordedFee } from '../../../../../../../lib/recorded-fee-payments';
import { offlineLedgerAccess } from './access';

type MutationResult = { ok: true; message: string } | { ok: false; message: string };
export type ReversalResult = { ok: true; message: string } | { ok: false; message: string; review?: true };
export async function recordReceivedPayment(schoolId: string, rawInvoice: string, operationId: string, form: FormData): Promise<MutationResult> {
  const fields = recordPaymentFields.safeParse({method: form.get('method'), amount: form.get('amount'),
    receivedOn: form.get('receivedOn'), confirmed: form.get('confirmed')});
  if (!fields.success) return {ok: false, message: 'Enter an amount, date and method and confirm that the money was already received.'};
  const access = await offlineLedgerAccess(schoolId, rawInvoice, 'record');
  const input = newRecordedFeePayment.safeParse({
    ...fields.data, operationId, amountMinor: exactRecordedMinor(fields.data.amount, access.invoice.currencyMinorDigits),
  });
  if (!input.success) return {ok: false, message: 'Enter a positive amount with the invoice currency’s exact decimal precision.'};
  try {
    const { receipt, fresh } = await recordOfflineFee(access.token, access.school.id, access.invoice.id, input.data);
    revalidatePath(access.ledgerUrl);
    return {ok: true, message: (fresh ? 'Recorded as ' : 'Previously recorded as ') + receipt.receiptReference +
      (receipt.reversed ? ' (this receipt was subsequently reversed).' : '. No money was moved.')};
  } catch (error) {
    const status = error instanceof ApiError ? error.status : 0;
    if (status === 409) revalidatePath(access.ledgerUrl);
    return {ok: false, message: status === 400 ? 'Check that the received date is between invoice issue and today in the school’s time zone.' :
      status === 409 ? 'The remaining balance or details changed. Check the ledger and retry the exact original details if this attempt may already have been recorded.' :
      status === 401 || status === 403 || status === 404 ? 'Your access or this issued invoice changed. No new attempt was started.' :
      'Recording could not be confirmed. Check the ledger and retry the same details; the original operation will be reused.'};
  }
}
export async function reverseReceivedPayment(schoolId: string, rawInvoice: string, rawPayment: string, form: FormData): Promise<ReversalResult> {
  const id = schoolIdSchema.safeParse(rawPayment);
  const fields = reversalFields.safeParse({reason: form.get('reason'), confirmed: form.get('confirmed')});
  if (!id.success || !fields.success) return {ok: false, message: 'Enter a short non-sensitive reason and confirm this is not a refund.'};
  const access = await offlineLedgerAccess(schoolId, rawInvoice, 'reverse');
  try {
    const receipt = await reverseRecordedFee(access.token, access.school.id, access.invoice.id, id.data, fields.data.reason);
    revalidatePath(access.ledgerUrl);
    return {ok: true, message: receipt.receiptReference + ' was reversed in the ledger. No refund was sent.'};
  } catch (error) {
    if (error instanceof ApiError && error.status === 400)
      return {ok: false, message: 'Check the non-sensitive reversal reason before submitting.'};
    if (error instanceof ApiError && error.status === 409)
      return {ok: false, review: true, message: 'This receipt already has a different reversal. Check its current ledger status.'};
    return {ok: false, review: true, message: 'Reversal could not be confirmed. Check this receipt’s current status before doing anything else.'};
  }
}
