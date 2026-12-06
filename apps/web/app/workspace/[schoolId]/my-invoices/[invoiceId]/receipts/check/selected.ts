import 'server-only';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import { familyReceiptCursor } from '../../../../../../../lib/family-receipt-contracts';
import { familyReceiptPoint } from '../../../../../../../lib/family-receipt-point';
import { exactFamilyReceipt } from '../../../../../../../lib/family-receipts';
import { familyInvoice } from '../../../../../../../lib/fee-invoices';

export type SelectedReceiptPage = {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
};

export async function selectedFamilyReceipt({ params, searchParams }: SelectedReceiptPage, exactQuery = false) {
  const { schoolId, invoiceId } = await params;
  const id = schoolIdSchema.safeParse(invoiceId);
  const query = await searchParams;
  if (exactQuery && Object.keys(query).some((key) => !['reference', 'after', 'invoiceAfter'].includes(key))) notFound();
  const after = familyReceiptCursor.optional().safeParse(query.after);
  const invoiceAfter = schoolIdSchema.optional().safeParse(query.invoiceAfter);
  const reference = query.reference;
  if (!id.success || !after.success || !invoiceAfter.success ||
      typeof reference !== 'string' || !familyReceiptPoint(reference)) notFound();
  const { school, token } = await signedSchool(schoolId);
  const root = '/workspace/' + school.id + '/my-invoices/' + id.data + '/receipts';
  const context = new URLSearchParams({ ...(invoiceAfter.data ? { invoiceAfter: invoiceAfter.data } : {}),
    ...(after.data ? { after: after.data } : {}) });
  const history = root + (context.size ? '?' + context : '');
  const selection = new URLSearchParams({ ...Object.fromEntries(context), reference }).toString();
  const status = root + '/check?' + selection;
  const print = root + '/check/print?' + selection;
  const read = await academicView((async () => {
    const readInvoice = () => familyInvoice(token, school.id, id.data, { requireCompleteResponse: true });
    const { invoice } = await readInvoice();
    const receipt = await exactFamilyReceipt(token, school.id, invoice, reference);
    if (!receipt) return null;
    const { invoice: current } = await readInvoice();
    if (current.reference !== invoice.reference || current.currency !== invoice.currency ||
        current.currencyMinorDigits !== invoice.currencyMinorDigits || current.totalMinor !== invoice.totalMinor ||
        current.issuedAt !== invoice.issuedAt) throw new Error('Unexpected issued invoice proof');
    return { invoice: current, receipt };
  })().catch((cause: unknown) => {
    if (cause instanceof ApiError && (cause.status === 401 || cause.status === 403 || cause.status === 404)) throw cause;
    return undefined;
  }));
  if (read === null) notFound();
  return { school, invoiceAfter: invoiceAfter.data, history, status, print, read };
}
