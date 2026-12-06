import type { Metadata } from 'next';
import { showMinorAmount } from '../../../../../../../../lib/fee-plan-contracts';
import { selectedFamilyReceipt, type SelectedReceiptPage } from '../selected';
import { PrintReceiptCopy, ReceiptCopyHistoryGuard } from './controls';
import styles from './receipt-copy.module.css';

export const metadata: Metadata = {
  title: 'Print recorded receipt copy', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function ReceiptCopyPage(page: SelectedReceiptPage) {
  const { school, status, print, read } = await selectedFamilyReceipt(page, true);
  return <div className={styles.frame}>
    <ReceiptCopyHistoryGuard />
    <main id="content" className={styles.page}>
      <h1>Print recorded receipt copy</h1>
      <nav className={styles.actions} aria-label="Private receipt copy controls">
        <a className="button secondary" href={status}>Back to this receipt status</a>
        {read && <PrintReceiptCopy />}
      </nav>
      {read ? <article className="panel" aria-labelledby="receipt-copy-heading">
        <p>{school.displayName}</p>
        <h2 id="receipt-copy-heading">Recorded receipt copy</h2>
        <dl className={styles.details}>
          <div><dt>Receipt reference</dt><dd>{read.receipt.receiptReference}</dd></div>
          <div><dt>Issued invoice</dt><dd>{read.invoice.reference}</dd></div>
          <div><dt>Received on</dt><dd><time dateTime={read.receipt.receivedOn}>{read.receipt.receivedOn}</time></dd></div>
          <div><dt>Recorded amount</dt><dd>{showMinorAmount(read.receipt.amountMinor, read.invoice.currencyMinorDigits, read.invoice.currency)}</dd></div>
          <div><dt>Status</dt><dd>{read.receipt.reversed ? 'Reversed' : 'Recorded'}</dd></div>
        </dl>
        <p>This copy shows the school’s ledger status when you opened this view. It is not a tax receipt or bank confirmation.</p>
        <p>A reversal does not show whether a refund was issued.</p>
      </article> : <section className="panel" aria-labelledby="receipt-copy-unavailable">
        <h2 id="receipt-copy-unavailable">Receipt copy unavailable</h2>
        <p role="status">The receipt could not be verified. No printable details are shown.</p>
        <a className="button secondary" href={print}>Check this receipt again</a>
      </section>}
    </main>
  </div>;
}
