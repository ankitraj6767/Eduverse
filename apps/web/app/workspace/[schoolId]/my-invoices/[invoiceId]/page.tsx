import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { familyReceiptCursor } from '../../../../../lib/family-receipt-contracts';
import { familyInvoice, IncompleteFamilyInvoiceRead } from '../../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../../lib/fee-plan-contracts';
import { InvoiceLines } from '../../fees/invoices/lines';
import { FamilyInvoiceFrame, FamilyInvoiceIssueTime } from '../frame';

export const metadata: Metadata = { title: 'Family invoice', robots: { index: false, follow: false } };
export default async function FamilyInvoicePage({ params, searchParams }: {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<{ invoiceAfter?: string | string[]; receiptAfter?: string | string[] }>;
}) {
  const { schoolId, invoiceId } = await params;
  const id = schoolIdSchema.safeParse(invoiceId);
  const query = await searchParams;
  const listCursor = schoolIdSchema.optional().safeParse(query.invoiceAfter);
  if (!id.success || !listCursor.success) notFound();
  // Optional presentation context does not participate in the exact invoice read.
  const receiptCursor = familyReceiptCursor.safeParse(query.receiptAfter);
  const { school, token } = await signedSchool(schoolId);
  const result = await academicView(familyInvoice(token, school.id, id.data, { requireCompleteResponse: true })).catch((error: unknown) => {
    if (error instanceof IncompleteFamilyInvoiceRead ||
        (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
  if (!result) {
    // School membership does not verify this invoice. Keep the recovery
    // neutral and let the next exact GET independently check current access.
    const retryContext = new URLSearchParams({
      ...(listCursor.data ? { invoiceAfter: listCursor.data } : {}),
      ...(receiptCursor.success ? { receiptAfter: receiptCursor.data } : {}),
    });
    const retry = '/workspace/' + school.id + '/my-invoices/' + id.data +
      (retryContext.size ? '?' + retryContext : '');
    return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Family invoice" detail invoiceAfter={listCursor.data}>
      <section className="panel" aria-labelledby="family-invoice-unavailable">
        <h2 id="family-invoice-unavailable">Invoice details are temporarily unavailable</h2>
        <p role="alert">The invoice details could not be checked. Try again or return to My invoices.</p>
        <a className="button secondary" href={retry}>Retry this invoice</a>
      </section>
    </FamilyInvoiceFrame>;
  }
  const { invoice, lines } = result;
  // The optional return hint only controls the link to the separately authorized ledger.
  const receiptContext = new URLSearchParams({
    ...(listCursor.data ? { invoiceAfter: listCursor.data } : {}),
    ...(receiptCursor.success ? { after: receiptCursor.data } : {}),
  });
  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title={invoice.reference} detail invoiceAfter={listCursor.data}>
    <section className="panel" aria-labelledby="family-invoice-summary">
      <h2 id="family-invoice-summary">Issued invoice</h2>
      <p><strong>Student:</strong> {invoice.studentName}</p>
      <p><strong>Issued at:</strong> <FamilyInvoiceIssueTime issuedAt={invoice.issuedAt} /></p>
      <p><strong>Total:</strong> {showMinorAmount(invoice.totalMinor, invoice.currencyMinorDigits, invoice.currency)}</p>
      <p className="hint">No payment is collected on this page.</p>
      <p><a className="button secondary" href={'/workspace/' + school.id + '/my-invoices/' + invoice.id + '/receipts' +
        (receiptContext.size ? '?' + receiptContext : '')}>View recorded fee receipts</a></p>
    </section>
    <InvoiceLines lines={lines} currency={invoice.currency} digits={invoice.currencyMinorDigits} />
  </FamilyInvoiceFrame>;
}
