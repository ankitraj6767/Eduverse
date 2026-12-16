import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../../../lib/contracts';
import { familyReceiptPoint } from '../../../../../../../../../lib/family-receipt-point';
import { IncompleteStaffInvoiceRead, staffInvoice } from '../../../../../../../../../lib/fee-invoices';
import { auditTimeLabel } from '../../../../../../../../../lib/school-audit-contracts';
import { IncompleteStaffFeeReceiptRead, staffRecordedFeeReceipt } from '../../../../../../../../../lib/recorded-fee-payments';
import { FeeFrame } from '../../../../../frame';
import { invoiceAccess } from '../../../../access';
import { RevalidatePrivatePage } from '../../../../../../my-report-cards/print-controls';

export const metadata: Metadata = {title: 'Recorded receipt status', robots: {index: false, follow: false}, referrer: 'no-referrer'};
export const dynamic = 'force-dynamic';

function temporarilyUnavailable(failure: unknown) {
  return (failure instanceof ApiError && (failure.status === 429 || failure.status >= 500 && failure.status < 600)) ||
    (failure instanceof DOMException && (failure.name === 'TimeoutError' || failure.name === 'AbortError')) ||
    (failure instanceof TypeError && failure.message === 'fetch failed' && failure.cause instanceof Error);
}

export default async function RecordedReceiptStatus({params, searchParams}: {
  params: Promise<{schoolId: string; invoiceId: string; receipt: string}>;
  searchParams?: Promise<{after?: string | string[]}>;
}) {
  const {schoolId, invoiceId, receipt: reference} = await params;
  if (!familyReceiptPoint(reference) || !schoolIdSchema.safeParse(invoiceId).success) notFound();
  const {school, token, base} = await invoiceAccess(schoolId);
  const ledgerUrl = base + '/' + invoiceId + '/recorded-payments';
  // This cursor only restores a ledger page; native receipt lookup never receives it.
  const after = schoolIdSchema.safeParse((await searchParams)?.after);
  const pageSuffix = after.success ? '?' + new URLSearchParams({ after: after.data }) : '';
  const here = ledgerUrl + '/check/' + reference + pageSuffix;
  const verified = await academicView(staffInvoice(token,school.id,invoiceId,{requireCompleteResponse: true})).catch((failure: unknown) => {
    if (failure instanceof IncompleteStaffInvoiceRead || temporarilyUnavailable(failure)) return null;
    throw failure;
  });
  if (!verified) return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Recorded receipt status" detail>
    <section className="panel" aria-labelledby="receipt-invoice-unverified">
      <h2 id="receipt-invoice-unverified">The issued invoice could not be verified</h2>
      <p role="status">No receipt details were checked. This check made no changes.</p>
      <p><a className="button secondary" href={here}>Check this receipt again</a></p>
      <p><a className="button secondary" href={base}>Back to school invoices</a></p>
    </section>
  </FeeFrame>;
  const {invoice,totalMinor} = verified;
  if (invoice.state !== 'ISSUED') notFound();
  const current = await academicView(staffRecordedFeeReceipt(token,school.id,invoice.id,reference)).catch((failure: unknown) => {
    if (failure instanceof IncompleteStaffFeeReceiptRead ||
        (failure instanceof ApiError && failure.status === 409) ||
        temporarilyUnavailable(failure)) return 'unavailable' as const;
    throw failure;
  });
  if (current === null) notFound();
  const trusted = current !== 'unavailable' && current.balance.currency === invoice.currency &&
    current.balance.currencyMinorDigits === invoice.currencyMinorDigits && current.balance.invoiceMinor === totalMinor;

  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Recorded receipt status" detail>
    <RevalidatePrivatePage />
    <nav className="workspace-tools" aria-label="Receipt navigation">
      <a className="button secondary" href={ledgerUrl + pageSuffix}>Back to recorded payments</a>
    </nav>
    <section className="panel" aria-labelledby="exact-recorded-receipt">
      <h2 id="exact-recorded-receipt">Current reversal status</h2>
      {trusted ? <>
        <p><code>{current.receipt.receiptReference}</code></p>
        {current.receipt.reversed ? <>
          <p>Reversed in the ledger.</p>
          <p>Reversal recorded <time dateTime={current.receipt.reversedAt}>{auditTimeLabel(current.receipt.reversedAt)}</time></p>
        </> : <p>No reversal is recorded for this receipt.</p>}
        <p>This is the current ledger status, not a confirmation of any earlier attempt. This check does not send a refund.</p>
      </> : <p role="alert">We couldn’t verify the current reversal status. No action was sent by this check.</p>}
      <p><a className="button secondary" href={here}>Check this receipt again</a></p>
    </section>
  </FeeFrame>;
}
