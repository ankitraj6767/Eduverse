import 'server-only';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import { staffInvoice } from '../../../../../../../lib/fee-invoices';
import { RECORD_FEE_PAYMENT, REVERSE_FEE_PAYMENT } from '../../../../../../../lib/recorded-fee-payment-contracts';
import { invoiceAccess } from '../../access';

export async function offlineLedgerAccess(schoolId: string, rawInvoice: string, grant?: 'record' | 'reverse') {
  const id = schoolIdSchema.safeParse(rawInvoice);
  if (!id.success) notFound();
  const access = await invoiceAccess(schoolId);
  const canRecord = access.school.permissions.includes(RECORD_FEE_PAYMENT);
  const canReverse = access.school.permissions.includes(REVERSE_FEE_PAYMENT);
  if ((grant === 'record' && !canRecord) || (grant === 'reverse' && !canReverse)) notFound();
  const { invoice, totalMinor } = await academicView(staffInvoice(access.token, access.school.id, id.data));
  if (invoice.state !== 'ISSUED') notFound();
  const invoiceUrl = access.base + '/' + id.data;
  return {...access, canRecord, canReverse, invoice, totalMinor, invoiceUrl, ledgerUrl: invoiceUrl + '/recorded-payments'};
}
