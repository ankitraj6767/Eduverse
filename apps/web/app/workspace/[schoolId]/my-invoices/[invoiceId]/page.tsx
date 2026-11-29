import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { familyInvoice } from '../../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../../lib/fee-plan-contracts';
import { InvoiceLines } from '../../fees/invoices/lines';
import { FamilyInvoiceFrame } from '../frame';

export const metadata: Metadata = { title: 'Family invoice', robots: { index: false, follow: false } };
const issueClock = new Intl.DateTimeFormat('en-IN', {
  dateStyle: 'medium', timeStyle: 'medium', timeZone: 'UTC', hourCycle: 'h23',
});

export default async function FamilyInvoicePage({ params, searchParams }: {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<{ invoiceAfter?: string | string[] }>;
}) {
  const { schoolId, invoiceId } = await params;
  const id = schoolIdSchema.safeParse(invoiceId);
  const listCursor = schoolIdSchema.optional().safeParse((await searchParams).invoiceAfter);
  if (!id.success || !listCursor.success) notFound();
  const { school, token } = await signedSchool(schoolId);
  const { invoice, lines } = await academicView(familyInvoice(token, school.id, id.data));
  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title={invoice.reference} detail invoiceAfter={listCursor.data}>
    <section className="panel" aria-labelledby="family-invoice-summary">
      <h2 id="family-invoice-summary">Issued invoice</h2>
      <p><strong>Student:</strong> {invoice.studentName}</p>
      <p><strong>Issued at:</strong> <time dateTime={invoice.issuedAt}>{issueClock.format(new Date(invoice.issuedAt))} UTC</time></p>
      <p><strong>Total:</strong> {showMinorAmount(invoice.totalMinor, invoice.currencyMinorDigits, invoice.currency)}</p>
      <p className="hint">No payment is collected on this page.</p>
      <p><a className="button secondary" href={'/workspace/' + school.id + '/my-invoices/' + invoice.id + '/receipts' +
        (listCursor.data ? '?' + new URLSearchParams({ invoiceAfter: listCursor.data }) : '')}>View recorded fee receipts</a></p>
    </section>
    <InvoiceLines lines={lines} currency={invoice.currency} digits={invoice.currencyMinorDigits} />
  </FamilyInvoiceFrame>;
}
