import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { INVOICE_PAGE_SIZE } from '../../../../../lib/fee-invoice-contracts';
import { staffInvoices } from '../../../../../lib/fee-invoices';
import { FeeFrame } from '../frame';
import { invoiceAccess } from './access';
import { IssuedReferenceForm } from './issued-reference-form';

export const metadata: Metadata = { title: 'School invoices', robots: { index: false, follow: false } };

export default async function StaffInvoicesPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string }>;
}) {
  const { school, token, canIssue, base } = await invoiceAccess((await params).schoolId);
  const { after } = await searchParams;
  if (after !== undefined && !schoolIdSchema.safeParse(after).success) notFound();
  const invoices = await academicView(staffInvoices(token, school.id, after));
  const continuation = after ? '?' + new URLSearchParams({ after }) : '';
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="School invoices" detail>
    <p className="lead">Drafts are private to authorized staff. Issued invoices are visible to linked guardians in the family portal. No notices are sent, and no payments are charged.</p>
    {canIssue && <nav className="workspace-tools" aria-label="Invoice tools"><Link className="button" href={base + '/new'}>Generate invoice draft</Link></nav>}
    {!after && <IssuedReferenceForm key={school.id} school={school.id} />}
    <section className="panel" aria-labelledby="staff-invoice-list"><h2 id="staff-invoice-list">Invoices</h2>
      {invoices.length ? <ul className="academic-list">{invoices.slice(0, INVOICE_PAGE_SIZE).map((row) => <li key={row.id}>
        <div><strong>{row.reference}</strong><p className="hint">{row.state === 'DRAFT' ? 'Staff draft' : 'Issued to linked families'} · {row.currency}</p></div>
        <Link className="button secondary" href={base + '/' + row.id + continuation} aria-label={'View invoice ' + row.reference}>View invoice</Link>
      </li>)}</ul> : <p className="hint">No invoices are listed on this page.</p>}
      {(after || invoices.length > INVOICE_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Invoice pages">
        {after && <Link className="button secondary" href={base}>First page</Link>}
        {invoices.length > INVOICE_PAGE_SIZE && <Link className="button secondary" href={base + '?' + new URLSearchParams({ after: invoices[INVOICE_PAGE_SIZE - 1].id })}>Next page</Link>}
      </nav>}
    </section>
  </FeeFrame>;
}
