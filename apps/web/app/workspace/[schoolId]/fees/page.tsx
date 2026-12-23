import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../lib/contracts';
import { FEE_PAGE_SIZE, FEES_READ } from '../../../../lib/fee-plan-contracts';
import { feePlans } from '../../../../lib/fee-plans';
import { feeAccess } from './access';
import { FeeFrame } from './frame';

export const metadata: Metadata = { title: 'Fee plans', robots: { index: false, follow: false } };
export default async function FeeList({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string }>;
}) {
  const { school, token, canManage, url } = await feeAccess((await params).schoolId);
  const { after } = await searchParams;
  if (after !== undefined && !schoolIdSchema.safeParse(after).success) notFound();
  const records = await academicView(feePlans(token, school.id, after));
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Fee plans">
    <p className="lead">Review fee schedules for this school. Creating or publishing a fee plan does not send invoices, charge families or collect payments.</p>
    {(canManage || school.permissions.includes(FEES_READ)) && <nav className="workspace-tools" aria-label="Fee plan tools">
      {canManage && <Link className="button" href={url + '/new'}>New fee plan</Link>}
      {school.permissions.includes(FEES_READ) && <Link className="button secondary" href={url + '/invoices'}>School invoices</Link>}
      {school.permissions.includes(FEES_READ) && <a className="button secondary" href={url + '/recorded-receipt-summary'}>Recorded receipt date cohorts</a>}
    </nav>}
    <section className="panel" aria-labelledby="plan-list"><h2 id="plan-list">School fee plans</h2>
      {records.length ? <ul className="academic-list">{records.slice(0, FEE_PAGE_SIZE).map((row) => <li key={row.id}>
        <div><strong>{row.label}</strong><p className="hint">{row.currency} · {row.published ? 'Published' : 'Unpublished'}</p></div>
        <Link className="button secondary" href={url + '/' + row.id} aria-label={'View ' + row.label}>View plan</Link>
      </li>)}</ul> : <p className="hint">No fee plans are listed on this page.</p>}
      {(after || records.length > FEE_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Fee plan pages">
        {after && <Link className="button secondary" href={url}>First page</Link>}
        {records.length > FEE_PAGE_SIZE && <Link className="button secondary" href={url + '?' + new URLSearchParams({ after: records[FEE_PAGE_SIZE - 1].id })}>Next page</Link>}
      </nav>}
    </section>
  </FeeFrame>;
}
