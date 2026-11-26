import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicYears, academicClasses } from '../../../../../lib/api';
import { academicView } from '../../../../../lib/academic-view';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../../lib/contracts';
import { feeCurrencies } from '../../../../../lib/fee-plans';
import { feeAccess } from '../access';
import { FeeFrame } from '../frame';
import { FeeDraftForm } from './form';

export const metadata: Metadata = { title: 'New fee plan', robots: { index: false, follow: false } };
export default async function NewFeePlan({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ year?: string }>;
}) {
  const { school, token, url } = await feeAccess((await params).schoolId, true);
  const { year: query } = await searchParams;
  const canReadAcademics = school.permissions.includes(ACADEMICS_READ);
  if (query !== undefined && (!canReadAcademics || !schoolIdSchema.safeParse(query).success)) notFound();
  const years = canReadAcademics ? await academicView(academicYears(token, school.id)) : [];
  const year = years.find((item) => item.id === query);
  if (query && !year) notFound();
  const [currencies, classes] = !canReadAcademics || year ? await academicView(Promise.all([
    feeCurrencies(token, school.id),
    year ? academicClasses(token, school.id, year.id) : [],
  ])) : [[], []];
  const scope = year && { id: year.id, label: year.label, startsOn: year.startsOn, endsOn: year.endsOn };
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="New fee plan" detail>
    <p className="lead">Set the installment amounts and due dates. A new plan is unpublished, and its schedule cannot be edited after it is created.</p>
    {canReadAcademics && !year ? <section className="panel" aria-label="Academic year selection">
      <h2>Select an academic year</h2>
      {years.length ? <ul className="academic-list">{years.map((record) => <li key={record.id}>
        <strong>{record.label}</strong><Link href={url + '/new?' + new URLSearchParams({ year: record.id })}
          aria-label={'Select ' + record.label} className="button secondary">Select year</Link>
      </li>)}</ul> : <p className="hint">No academic years are available for this school yet.</p>}
    </section> : <>
      {year && <nav className="workspace-tools" aria-label="Fee plan year"><Link href={url + '/new'} className="button secondary">Choose another year</Link></nav>}
      {currencies.length ? <FeeDraftForm schoolId={school.id} year={scope} classes={classes} currencies={currencies} /> :
        <p className="alert" role="alert">No supported currencies were returned. Reload before creating a fee plan.</p>}
    </>}
  </FeeFrame>;
}
