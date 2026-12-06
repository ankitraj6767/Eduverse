import type { Metadata } from 'next';
import { showMinorAmount } from '../../../../../../../lib/fee-plan-contracts';
import { FamilyInvoiceFrame } from '../../../frame';
import styles from '../receipts.module.css';
import { selectedFamilyReceipt, type SelectedReceiptPage } from './selected';

export const metadata: Metadata = {
  title: 'Recorded receipt status', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function FamilyReceiptStatus(page: SelectedReceiptPage) {
  const { school, invoiceAfter, history, status, print, read } = await selectedFamilyReceipt(page);
  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Recorded receipt status"
    detail invoiceAfter={invoiceAfter}>
    <p><a href={history}>Back to receipt history</a></p>
    {!read ? <section className="panel" aria-labelledby="exact-receipt-unavailable">
      <h2 id="exact-receipt-unavailable">Receipt status unavailable</h2>
      <p role="status">The current receipt could not be verified. No receipt details are shown.</p>
      <a className="button secondary" href={status}>Check again</a>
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
      <a className="button secondary" href={status}>Check current status again</a>{' '}
      <a className="button secondary" href={print}>Open print view for this receipt</a>
    </section>}
  </FamilyInvoiceFrame>;
}
