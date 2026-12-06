import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { familyReceiptCursor, FAMILY_RECEIPT_PAGE } from '../../../../../../lib/family-receipt-contracts';
import { familyReceipts, IncompleteFamilyReceiptHistoryRead } from '../../../../../../lib/family-receipts';
import { familyInvoice, IncompleteFamilyInvoiceRead } from '../../../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../../../lib/fee-plan-contracts';
import { FamilyInvoiceFrame } from '../../frame';
import styles from './receipts.module.css';

export const metadata: Metadata = { title: 'Recorded fee receipts', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

const methods = { CASH: 'Cash', BANK_TRANSFER: 'Bank transfer', CHEQUE: 'Cheque', OTHER: 'Other' };

function temporarilyUnavailable(error: unknown) {
  return (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
    (error instanceof DOMException && error.name === 'TimeoutError');
}

export default async function FamilyReceiptsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<{ after?: string | string[]; invoiceAfter?: string | string[] }>;
}) {
  const { schoolId, invoiceId } = await params;
  const id = schoolIdSchema.safeParse(invoiceId);
  const query = await searchParams;
  const listCursor = schoolIdSchema.optional().safeParse(query.invoiceAfter);
  const cursor = familyReceiptCursor.optional().safeParse(query.after);
  if (!id.success || !cursor.success || !listCursor.success) notFound();
  const { school, token } = await signedSchool(schoolId);
  const detailPath = (invoiceId: string) => '/workspace/' + school.id + '/my-invoices/' + invoiceId;
  const listContext = listCursor.data ? { invoiceAfter: listCursor.data } : undefined;
  const receiptPagePath = (invoiceId: string, after?: string) => {
    const params = new URLSearchParams({ ...listContext, ...(after ? { after } : {}) });
    return detailPath(invoiceId) + '/receipts' + (params.size ? '?' + params : '');
  };
  const verified = await academicView(familyInvoice(token, school.id, id.data, { requireCompleteResponse: true })).catch((error: unknown) => {
    if (error instanceof IncompleteFamilyInvoiceRead || temporarilyUnavailable(error)) return null;
    throw error;
  });
  if (!verified) {
    // School membership isn't proof that this invoice may still be read.
    return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Recorded fee receipts" detail invoiceAfter={listCursor.data}>
      <section className="panel" aria-labelledby="receipt-invoice-unavailable">
        <h2 id="receipt-invoice-unavailable">Receipt page temporarily unavailable</h2>
        <p role="alert">The invoice could not be checked. Try this receipt page again or return to My invoices.</p>
        <a className="button secondary" href={receiptPagePath(id.data, cursor.data)}>Retry this receipt page</a>
      </section>
    </FamilyInvoiceFrame>;
  }
  const { invoice } = verified;
  const invoiceUrl = detailPath(invoice.id) + (listContext ? '?' + new URLSearchParams(listContext) : '');
  const receiptUrl = (after?: string) => receiptPagePath(invoice.id, after);
  let ledger: Awaited<ReturnType<typeof familyReceipts>>;
  try {
    ledger = await academicView(familyReceipts(token, school.id, invoice, cursor.data));
  } catch (cause) {
    // The exact invoice has already been authorized. Recover only from an
    // upstream availability or incomplete envelope, not a denial or inconsistent ledger.
    if (!(cause instanceof IncompleteFamilyReceiptHistoryRead) && !temporarilyUnavailable(cause)) throw cause;
    return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Recorded fee receipts" detail invoiceAfter={listCursor.data}>
      <section className="panel" aria-labelledby="receipt-unavailable">
        <h2 id="receipt-unavailable">Receipts are temporarily unavailable</h2>
        <p>Try this receipt page again, or return to the issued invoice.</p>
        <div className="workspace-tools">
          <a className="button" href={receiptUrl(cursor.data)}>Retry receipt page</a>
          <a className="button secondary" href={invoiceUrl}>Back to invoice</a>
        </div>
      </section>
    </FamilyInvoiceFrame>;
  }
  const { balance, payments } = ledger;
  const invoiceReturnContext = new URLSearchParams({ ...listContext, ...(cursor.data ? { receiptAfter: cursor.data } : {}) });
  const invoiceReturnUrl = detailPath(invoice.id) + (invoiceReturnContext.size ? '?' + invoiceReturnContext : '');
  const visible = payments.slice(0, FAMILY_RECEIPT_PAGE);
  const next = payments.length > FAMILY_RECEIPT_PAGE ? visible.at(-1)?.id : undefined;
  const amount = (minor: number) => showMinorAmount(minor, balance.currencyMinorDigits, balance.currency);
  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="Recorded fee receipts" detail invoiceAfter={listCursor.data}>
    <p><a className="button secondary" href={invoiceReturnUrl}>Back to invoice {invoice.reference}</a></p>
    <section className="panel" aria-labelledby="recorded-balance">
      <h2 id="recorded-balance">Invoice balance</h2>
      <dl className={styles.totals}>
        <div><dt>Invoice total</dt><dd>{amount(balance.invoiceMinor)}</dd></div>
        <div><dt>Payments counted toward this balance</dt><dd>{amount(balance.recordedMinor)}</dd></div>
        <div><dt>Remaining on this invoice</dt><dd>{amount(balance.remainingMinor)}</dd></div>
      </dl>
      <p className="hint">These totals cover the entire invoice, not just the receipts on this page.
        {' '}Reversed receipts are not included in the payments counted toward this balance.</p>
      {balance.remainingMinor > 0 && <p className="hint">This may include installments that are not yet due. Check the dates on the issued invoice.</p>}
      <p className="hint">This page shows payments recorded by the school. It does not collect payments or issue refunds.</p>
    </section>
    <section className="panel" aria-labelledby="receipts">
      <h2 id="receipts">Receipt history</h2>
      <details>
        <summary>Find a receipt on this invoice by reference</summary>
        <form method="get" action={detailPath(invoice.id) + '/receipts/check'} aria-label="Find recorded receipt by reference" className={styles.checkForm}>
          {listCursor.data && <input type="hidden" name="invoiceAfter" value={listCursor.data} />}
          {cursor.data && <input type="hidden" name="after" value={cursor.data} />}
          <p className="hint" id="exact-receipt-ref-hint">Enter the full reference, starting with RCPT-. No payment or refund is initiated.</p>
          <label>Receipt reference <input name="reference" required maxLength={37} minLength={37}
            pattern="RCPT-[0-9A-F]{32}" aria-describedby="exact-receipt-ref-hint" autoComplete="off" /></label>
          <button className="button secondary" type="submit">Check recorded receipt status</button>
        </form>
      </details>
      <p className="hint">Received dates use the school’s local calendar. A reversal does not indicate that a refund was issued.</p>
      {!visible.length && <p>{cursor.data ? 'No more receipts on this page.' : 'No receipts have been recorded for this invoice.'}</p>}
      {!!visible.length && <ul className={styles.list} role="list">
        {visible.map((receipt) => <li key={receipt.id}>
          <dl className={styles.receipt}>
            <div><dt>Receipt reference</dt><dd>{receipt.receiptReference}</dd></div>
            <div><dt>Received on</dt><dd><time dateTime={receipt.receivedOn}>{receipt.receivedOn}</time></dd></div>
            <div><dt>Payment method</dt><dd>{methods[receipt.method]}</dd></div>
            <div><dt>Amount</dt><dd>{amount(receipt.amountMinor)}</dd></div>
            <div><dt>Status</dt><dd>{receipt.reversed ? 'Reversed' : 'Recorded'}</dd></div>
          </dl>
        </li>)}
      </ul>}
      {(cursor.data || next) && <nav className="breadcrumb" aria-label="Receipt pages">
        {cursor.data && <a href={receiptUrl()}>First receipt page</a>}
        {next && <a href={receiptUrl(next)}>Next receipt page</a>}
      </nav>}
    </section>
  </FamilyInvoiceFrame>;
}
