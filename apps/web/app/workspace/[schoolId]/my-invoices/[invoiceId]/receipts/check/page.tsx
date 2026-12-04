import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import { familyReceiptCursor } from '../../../../../../../lib/family-receipt-contracts';
import { familyReceiptPoint } from '../../../../../../../lib/family-receipt-point';
import { exactFamilyReceipt } from '../../../../../../../lib/family-receipts';
import { familyInvoice } from '../../../../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../../../../lib/fee-plan-contracts';
import { FamilyInvoiceFrame } from '../../../frame';
import styles from '../receipts.module.css';

export const metadata: Metadata = {
  title: 'Recorded receipt status', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function FamilyReceiptStatus({ params, searchParams }: {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, invoiceId } = await params;
  const id = schoolIdSchema.safeParse(invoiceId);
  const query = await searchParams;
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
  const retry = root + '/check?' + new URLSearchParams({ ...Object.fromEntries(context), reference });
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

  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Recorded receipt status"
    detail invoiceAfter={invoiceAfter.data}>
    <p><a href={history}>Back to receipt history</a></p>
    {!read ? <section className="panel" aria-labelledby="exact-receipt-unavailable">
      <h2 id="exact-receipt-unavailable">Receipt status unavailable</h2>
      <p role="status">The current receipt could not be verified. No receipt details are shown.</p>
      <a className="button secondary" href={retry}>Check again</a>
    </section> : <section className="panel" aria-labelledby="exact-receipt-status">
      <h2 id="exact-receipt-status">Current receipt status</h2>
      <dl className={styles.totals}>
        <div><dt>Receipt reference</dt><dd>{read.receipt.receiptReference}</dd></div>
        <div><dt>Issued invoice</dt><dd>{read.invoice.reference}</dd></div>
        <div><dt>Received on</dt><dd><time dateTime={read.receipt.receivedOn}>{read.receipt.receivedOn}</time></dd></div>
        <div><dt>Recorded amount</dt><dd>{showMinorAmount(read.receipt.amountMinor, read.invoice.currencyMinorDigits, read.invoice.currency)}</dd></div>
        <div><dt>Status</dt><dd>{read.receipt.reversed ? 'Reversed' : 'Recorded'}</dd></div>
      </dl>
      <p>The school’s ledger records this status. A reversal does not show whether a refund was issued.</p>
      <a className="button secondary" href={retry}>Check current status again</a>
    </section>}
  </FamilyInvoiceFrame>;
}
