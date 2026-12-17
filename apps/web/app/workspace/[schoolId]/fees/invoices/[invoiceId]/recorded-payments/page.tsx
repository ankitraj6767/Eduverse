import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError } from '../../../../../../../lib/api';
import { academicView } from '../../../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import { showMinorAmount } from '../../../../../../../lib/fee-plan-contracts';
import { familyReceiptPoint } from '../../../../../../../lib/family-receipt-point';
import { auditTimeLabel } from '../../../../../../../lib/school-audit-contracts';
import { invoiceIntegrityPath } from '../../../../../../../lib/invoice-integrity-contracts';
import { RECORDED_PAYMENT_PAGE, recordedFeeMethodLabels, staffReceiptRowsReconcile } from '../../../../../../../lib/recorded-fee-payment-contracts';
import { IncompleteStaffFeeLedgerRead, staffRecordedFeeLedger } from '../../../../../../../lib/recorded-fee-payments';
import { FeeFrame } from '../../../frame';
import { offlineLedgerAccess } from './access';
import { RecordFeeForm } from './record-form';
import { ReverseFeeForm } from './reverse-form';

export const metadata: Metadata = { title: 'Recorded fee payments', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export default async function OfflinePaymentLedger({params, searchParams}: {
  params: Promise<{schoolId: string; invoiceId: string}>;
  searchParams: Promise<{after?: string | string[]; receipt?: string | string[]}>;
}) {
  const {schoolId, invoiceId} = await params;
  const query = await searchParams;
  const cursor = schoolIdSchema.optional().safeParse(query.after);
  if (!cursor.success) notFound();
  const access = await offlineLedgerAccess(schoolId, invoiceId);
  const { token, school, invoice, invoiceUrl, ledgerUrl, canRecord, canReverse } = access;
  const pageSuffix = cursor.data ? '?' + new URLSearchParams({ after: cursor.data }) : '';
  const integrityUrl=invoiceIntegrityPath(school.id,invoice.id,cursor.data??'first');
  const receipt = typeof query.receipt === 'string' && query.receipt.length <= 80 ? query.receipt.trim() : '';
  // Accept ASCII receipt identifiers only, then keep the native exact-reference format.
  const reference = /^[Rr][Cc][Pp][Tt]-[0-9A-Fa-f]{32}$/.test(receipt) ? receipt.toUpperCase() : '';
  const point = reference ? familyReceiptPoint(reference) : null;
  const check = (reference: string) => ledgerUrl + '/check/' + reference + pageSuffix;
  if (point) redirect(check(reference));
  const navigation = <nav className="workspace-tools" aria-label="Ledger navigation">
    <Link prefetch={false} className="button secondary" href={invoiceUrl}>Back to {invoice.reference}</Link>
    <a className="button secondary" href={ledgerUrl + (cursor.data ? '?after=' + cursor.data : '')}>Refresh ledger</a>
    <a className="button secondary" href={integrityUrl}>Open the read-only integrity check for this invoice</a>
  </nav>;
  const unavailable = (message: string) => <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Recorded fee payments" detail>
    {navigation}
    <section className="panel" aria-labelledby="unverified-ledger">
      <h2 id="unverified-ledger">Ledger view unavailable</h2>
      <p role="alert">{message} Amounts and payment actions are hidden.</p>
    </section>
  </FeeFrame>;
  let ledger;
  try {
    ledger = await academicView(staffRecordedFeeLedger(token, school.id, invoice.id, cursor.data));
  } catch (cause) {
    // Recover only after exact issued-invoice access, without interpreting
    // an incomplete envelope as a valid amount, receipt or end of this page.
    if (cause instanceof IncompleteStaffFeeLedgerRead ||
        (cause instanceof ApiError && cause.status >= 500 && cause.status < 600) ||
        (cause instanceof DOMException && (cause.name === 'TimeoutError' || cause.name === 'AbortError')) ||
        (cause instanceof TypeError && cause.message === 'fetch failed' && cause.cause instanceof Error))
      return unavailable('Recorded receipts could not be loaded right now.');
    throw cause;
  }
  const { balance, payments } = ledger;
  if (balance.currency !== invoice.currency || balance.currencyMinorDigits !== invoice.currencyMinorDigits ||
      balance.invoiceMinor !== access.totalMinor || !staffReceiptRowsReconcile(ledger, cursor.data)) {
    return unavailable('The receipt page and invoice balance could not be reconciled.');
  }
  const rows = payments.slice(0, RECORDED_PAYMENT_PAGE);
  const amount = (value: number) => showMinorAmount(value, balance.currencyMinorDigits, balance.currency);
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Recorded fee payments" detail>
    {navigation}
    <p className="hint">Private offline ledger for {invoice.reference}. This page records money already received elsewhere. It cannot charge, transfer, or refund money. Never enter bank account or card details.</p>
    <div className="academic-layout">
      <section className="panel" aria-labelledby="fee-balance">
        <h2 id="fee-balance">Invoice balance</h2>
        <dl className="academic-list">
          <div><dt>Invoice total</dt><dd>{amount(balance.invoiceMinor)}</dd></div>
          <div><dt>Currently recorded</dt><dd>{amount(balance.recordedMinor)}</dd></div>
          <div><dt>Remaining balance</dt><dd>{amount(balance.remainingMinor)}</dd></div>
        </dl>
      </section>
      {canRecord && <section className="panel" aria-labelledby="record-offline">
        <h2 id="record-offline">Record money already received</h2>
        <p className="hint">Use the actual received date in the school’s time zone, not the date you record it.</p>
        <RecordFeeForm key={invoice.id} school={school.id} invoice={invoice.id} currency={invoice.currency} digits={invoice.currencyMinorDigits} />
      </section>}
    </div>
    <section className="panel" aria-labelledby="find-receipt">
      <h2 id="find-receipt">Find a recorded receipt</h2>
      <p>Check a receipt reference for this invoice without paging through the ledger. This changes no records.</p>
      <form action={ledgerUrl} method="get" aria-label="Find a recorded receipt">
        {cursor.data && <input type="hidden" name="after" value={cursor.data} />}
        <label htmlFor="printed-receipt">Printed receipt reference</label>
        <input id="printed-receipt" name="receipt" type="text" maxLength={80} autoComplete="off" spellCheck={false}
          placeholder="RCPT-…" required />
        <button className="button secondary" type="submit">Check receipt</button>
      </form>
      {query.receipt !== undefined && <p role="alert">Enter the complete RCPT reference printed on the receipt.</p>}
    </section>
    <section className="panel attendance-roster" aria-labelledby="receipts">
      <h2 id="receipts">Recorded receipts</h2>
      {rows.length ? <ul className="academic-list">{rows.map((entry) => <li key={entry.id}>
        <div className="min-w-0">
          <h3 className="break-all">{entry.receiptReference}</h3>
          <p>{amount(entry.amountMinor)} · {recordedFeeMethodLabels[entry.method]} · Received <time dateTime={entry.receivedOn}>{entry.receivedOn}</time></p>
          <p><a className="text-link" href={check(entry.receiptReference)}>Review receipt status</a></p>
          {entry.reversed ? <>
            <p>Reversed in the ledger. No refund sent.</p>
            <p>Reversal recorded <time dateTime={entry.reversedAt}>{auditTimeLabel(entry.reversedAt)}</time></p>
          </> : canReverse &&
            <ReverseFeeForm school={school.id} invoice={invoice.id} payment={entry.id}
              checkUrl={ledgerUrl + '/check/' + entry.receiptReference} />}
        </div>
      </li>)}</ul> : <p>No recorded receipts on this page.</p>}
      {(cursor.data || payments.length > RECORDED_PAYMENT_PAGE) && <nav className="workspace-tools" aria-label="Ledger pages">
        {cursor.data && <Link prefetch={false} href={ledgerUrl}>First receipt page</Link>}
        {payments.length > RECORDED_PAYMENT_PAGE && <Link prefetch={false} href={ledgerUrl + '?after=' + rows.at(-1)!.id}>Next receipt page</Link>}
      </nav>}
    </section>
  </FeeFrame>;
}
