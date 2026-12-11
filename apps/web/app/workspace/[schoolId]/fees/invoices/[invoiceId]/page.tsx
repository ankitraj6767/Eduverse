import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { IncompleteStaffInvoiceRead, staffInvoice } from '../../../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../../../lib/fee-plan-contracts';
import { studentRecord } from '../../../../../../lib/student-record-api';
import { FeeFrame } from '../../frame';
import { invoiceAccess } from '../access';
import { InvoiceLines } from '../lines';
import { IssueDraftControl } from './issue';

export const metadata: Metadata = { title: 'School invoice', robots: { index: false, follow: false } };

export default async function StaffInvoicePage({ params, searchParams }: {
  params: Promise<{ schoolId: string; invoiceId: string }>;
  searchParams: Promise<{ after?: string | string[] }>;
}) {
  const raw = await params;
  const id = schoolIdSchema.safeParse(raw.invoiceId);
  if (!id.success) notFound();
  const { school, token, canIssue, base } = await invoiceAccess(raw.schoolId);
  // This is only the list return location; it never selects or authorizes this invoice.
  const after = schoolIdSchema.safeParse((await searchParams).after);
  const continuation = after.success ? '?' + new URLSearchParams({ after: after.data }) : '';
  const back = base + continuation;
  const detail = await academicView(staffInvoice(token, school.id, id.data, { requireCompleteResponse: true }))
    .catch((cause: unknown) => {
      if (cause instanceof IncompleteStaffInvoiceRead) return null;
      throw cause;
    });
  if (!detail) return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="School invoice" detail>
    <section className="panel" aria-labelledby="unverified-staff-invoice">
      <h2 id="unverified-staff-invoice">Invoice could not be verified</h2>
      <p role="status">The whole invoice was not available. No invoice or source plan was opened.</p>
      <nav className="workspace-tools" aria-label="Invoice recovery">
        <a className="button secondary" href={base + '/' + id.data + continuation}>Reload this invoice</a>
        <Link className="button secondary" href={back}>Back to invoices</Link>
      </nav>
    </section>
  </FeeFrame>;
  const { invoice, lines, totalMinor } = detail;
  const student = school.permissions.includes('students.read') ?
    await academicView(studentRecord(token, school.id, invoice.studentId).catch((error: unknown) => {
      if (error instanceof ApiError && error.status === 401) throw error;
      return null;
    })) : null;
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title={invoice.reference} detail>
    <nav className="workspace-tools" aria-label="Invoice navigation">
      <Link className="button secondary" href={back}>Back to invoices</Link>
      <a className="button secondary" href={'/workspace/' + school.id + '/fees/' + invoice.planId}>View source fee plan</a>
      {invoice.state === 'ISSUED' && <Link className="button secondary" prefetch={false} href={base + '/' + invoice.id + '/recorded-payments'}>Recorded payments</Link>}
      {invoice.state === 'ISSUED' && <a className="button secondary" href={base + '/' + invoice.id + '/integrity'}>Ledger integrity check</a>}
    </nav>
    <div className="academic-layout">
      <section className="panel" aria-labelledby="invoice-summary">
        <h2 id="invoice-summary">Invoice summary</h2>
        <p><strong>Status:</strong> {invoice.state === 'DRAFT' ? 'Staff draft' : 'Issued to linked families'}</p>
        {student ? <p><strong>Student:</strong> {student.displayName} · {student.studentNumber}</p> :
          <p><strong>Student ID:</strong> <code className="break-all">{invoice.studentId}</code></p>}
        <p><strong>Total:</strong> {showMinorAmount(totalMinor, invoice.currencyMinorDigits, invoice.currency)}</p>
        <p className="hint">This is a fixed snapshot of the fee plan. Issuing it does not send a notice or charge a payment.</p>
      </section>
      {canIssue && <IssueDraftControl key={invoice.id} schoolId={school.id} summary={invoice} />}
    </div>
    <InvoiceLines lines={lines} currency={invoice.currency} digits={invoice.currencyMinorDigits} />
  </FeeFrame>;
}
