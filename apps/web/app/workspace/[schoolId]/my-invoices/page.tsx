import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { schoolIdSchema } from '../../../../lib/contracts';
import { INVOICE_PAGE_SIZE } from '../../../../lib/fee-invoice-contracts';
import { familyInvoices, IncompleteFamilyInvoiceRead, NonAdvancingFamilyInvoicePage } from '../../../../lib/fee-invoices';
import { showMinorAmount } from '../../../../lib/fee-plan-contracts';
import { FamilyInvoiceFrame, FamilyInvoiceIssueTime } from './frame';

export const metadata: Metadata = { title: 'My invoices', robots: { index: false, follow: false } };

export default async function FamilyInvoicesPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string | string[] }>;
}) {
  const cursor = schoolIdSchema.optional().safeParse((await searchParams).after);
  if (!cursor.success) notFound();
  const after = cursor.data;
  const { school, token } = await signedSchool((await params).schoolId);
  const rows = await academicView(familyInvoices(token, school.id, after)).catch((error: unknown) => {
    if (error instanceof NonAdvancingFamilyInvoicePage || error instanceof IncompleteFamilyInvoiceRead ||
        (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
  const base = '/workspace/' + school.id + '/my-invoices';
  if (rows === null) {
    const retry = base + (after ? '?' + new URLSearchParams({ after }) : '');
    return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="My invoices">
      <section className="panel" aria-labelledby="family-invoice-list-unverified">
        <h2 id="family-invoice-list-unverified">Issued invoice list could not be verified</h2>
        <p id="family-invoice-list-unverified-help" role="alert">No invoices were shown. Reload to check this page again.</p>
        <a className="button secondary" aria-describedby="family-invoice-list-unverified-help" href={retry}>Reload this invoice page</a>
      </section>
    </FamilyInvoiceFrame>;
  }
  return <FamilyInvoiceFrame schoolId={school.id} schoolName={school.displayName} title="My invoices">
    <p className="lead">Only issued invoices for students linked to your account appear here. Eduverse does not collect payments from this page.</p>
    <section className="panel" aria-labelledby="family-invoice-list"><h2 id="family-invoice-list">Issued invoices</h2>
      {rows.length ? <ul className="academic-list">{rows.slice(0, INVOICE_PAGE_SIZE).map((row, index) => <li key={row.id}>
        <div><strong>{row.reference}</strong><p>{row.studentName}</p>
          <p id={'family-invoice-issue-' + index} className="hint">Issued: <FamilyInvoiceIssueTime issuedAt={row.issuedAt} /></p>
          <p className="hint">{showMinorAmount(row.totalMinor, row.currencyMinorDigits, row.currency)}</p></div>
        <Link className="button secondary" prefetch={false}
          href={base + '/' + row.id + (after ? '?' + new URLSearchParams({ invoiceAfter: after }) : '')}
          aria-label={'View invoice ' + row.reference} aria-describedby={'family-invoice-issue-' + index}>View invoice</Link>
      </li>)}</ul> : <p className="hint">No issued invoices are available for your linked students on this page.</p>}
      {(after || rows.length > INVOICE_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Family invoice pages">
        {after && <Link className="button secondary" href={base}>First page</Link>}
        {rows.length > INVOICE_PAGE_SIZE && <Link className="button secondary" href={base + '?' + new URLSearchParams({ after: rows[INVOICE_PAGE_SIZE - 1].id })}>Next page</Link>}
      </nav>}
    </section>
  </FamilyInvoiceFrame>;
}
