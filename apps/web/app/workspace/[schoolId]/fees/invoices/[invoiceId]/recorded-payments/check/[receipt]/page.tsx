import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../../../lib/contracts';
import { familyReceiptPoint } from '../../../../../../../../../lib/family-receipt-point';
import { staffInvoice } from '../../../../../../../../../lib/fee-invoices';
import { auditTimeLabel } from '../../../../../../../../../lib/school-audit-contracts';
import { IncompleteStaffFeeReceiptRead, staffRecordedFeeReceipt } from '../../../../../../../../../lib/recorded-fee-payments';
import { FeeFrame } from '../../../../../frame';
import { invoiceAccess } from '../../../../access';
import { RevalidatePrivatePage } from '../../../../../../my-report-cards/print-controls';

export const metadata: Metadata = {title: 'Recorded receipt status', robots: {index: false, follow: false}, referrer: 'no-referrer'};
export const dynamic = 'force-dynamic';

export default async function RecordedReceiptStatus({params}: {
  params: Promise<{schoolId: string; invoiceId: string; receipt: string}>;
}) {
  const {schoolId, invoiceId, receipt: reference} = await params;
  if (!familyReceiptPoint(reference) || !schoolIdSchema.safeParse(invoiceId).success) notFound();
  const {school, token, base} = await invoiceAccess(schoolId);
  const {invoice,totalMinor} = await academicView(staffInvoice(token,school.id,invoiceId,{requireCompleteResponse: true}));
  if (invoice.state !== 'ISSUED') notFound();

  const ledgerUrl = base + '/' + invoice.id + '/recorded-payments';
  const here = ledgerUrl + '/check/' + reference;
  const current = await academicView(staffRecordedFeeReceipt(token,school.id,invoice.id,reference)).catch((failure: unknown) => {
    if (failure instanceof IncompleteStaffFeeReceiptRead ||
        (failure instanceof ApiError && (failure.status === 409 || failure.status === 429 || failure.status >= 500)) ||
        failure instanceof TypeError || (failure instanceof DOMException && failure.name === 'TimeoutError')) return 'unavailable' as const;
    throw failure;
  });
  if (current === null) notFound();
  const trusted = current !== 'unavailable' && current.balance.currency === invoice.currency &&
    current.balance.currencyMinorDigits === invoice.currencyMinorDigits && current.balance.invoiceMinor === totalMinor;

  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Recorded receipt status" detail>
    <RevalidatePrivatePage />
    <nav className="workspace-tools" aria-label="Receipt navigation">
      <a className="button secondary" href={ledgerUrl}>Back to recorded payments</a>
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
