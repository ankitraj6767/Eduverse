import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../../lib/academic-view';
import { classRoster, DIRECTORY_LIMIT, students } from '../../../../../../lib/api';
import { ACADEMICS_READ, cursorSchema, schoolIdSchema } from '../../../../../../lib/contracts';
import { FEE_PAGE_SIZE } from '../../../../../../lib/fee-plan-contracts';
import { feePlan, feePlans, feePlanReadUnavailable } from '../../../../../../lib/fee-plans';
import { FeeFrame } from '../../frame';
import { invoiceAccess } from '../access';
import { GenerateDraftForm } from './form';

export const metadata: Metadata = { title: 'Generate invoice draft', robots: { index: false, follow: false } };
type Query = { plan?: string; planAfter?: string; studentAfter?: string };

export default async function GenerateDraftPage({ params, searchParams }: { params: Promise<{ schoolId: string }>; searchParams: Promise<Query> }) {
  const { school, token, base } = await invoiceAccess((await params).schoolId, true);
  const { plan, planAfter, studentAfter } = await searchParams;
  const studentCursor = cursorSchema.safeParse(studentAfter ?? '');
  if ([plan, planAfter].some((value) => value !== undefined && !schoolIdSchema.safeParse(value).success) ||
      (!plan && studentAfter !== undefined) || (plan && planAfter !== undefined) || !studentCursor.success) notFound();
  const url = base + '/new';
  const chosen = (id: string, after?: string) => url + '?' + new URLSearchParams({ plan: id, ...(after ? { studentAfter: after } : {}) });
  const plans = plan ? [] : await academicView(feePlans(token, school.id, planAfter));
  const selected = plan ? await academicView(feePlan(token, school.id, plan)).then(detail => detail.plan).catch((cause: unknown) => {
    if (feePlanReadUnavailable(cause)) return null;
    throw cause;
  }) : null;
  if (plan && !selected) return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Generate invoice draft" detail>
    <nav className="workspace-tools" aria-label="Draft navigation">
      <Link className="button secondary" href={base}>Back to invoices</Link>
      <Link className="button secondary" href={url}>Choose another plan</Link>
    </nav>
    <section className="panel" aria-labelledby="invoice-plan-unverified">
      <h2 id="invoice-plan-unverified">Current fee plan not verified</h2>
      <p role="alert">The selected plan could not be verified. No student selection or draft action is shown.</p>
      <p><a className="button secondary" href={chosen(plan, studentCursor.data)}>Check this exact fee plan again</a></p>
    </section>
  </FeeFrame>;
  const canReadStudents = school.permissions.includes('students.read');
  const canReadAcademics = school.permissions.includes(ACADEMICS_READ);
  const candidates = selected?.published && canReadStudents ?
    await academicView(selected.classId && canReadAcademics ?
      classRoster(token, school.id, selected.yearId, selected.classId, studentCursor.data) :
      students(token, school.id, studentCursor.data)) : [];

  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Generate invoice draft" detail>
    <p className="lead">A draft snapshots a published fee plan for one student. It is not visible to families until a staff member issues it separately.</p>
    <nav className="workspace-tools" aria-label="Draft navigation">
      <Link className="button secondary" href={base}>Back to invoices</Link>
      {selected && <Link className="button secondary" href={url}>Choose another plan</Link>}
    </nav>
    {!selected ? <section className="panel" aria-labelledby="published-plans">
      <h2 id="published-plans">Select a published fee plan</h2>
      {plans.slice(0, FEE_PAGE_SIZE).some((row) => row.published) ? <ul className="academic-list">
        {plans.slice(0, FEE_PAGE_SIZE).filter((row) => row.published).map((row) => <li key={row.id}><strong>{row.label}</strong>
          <Link className="button secondary" href={chosen(row.id)} aria-label={'Select plan ' + row.label}>Select plan</Link></li>)}
      </ul> : <p className="hint">No published fee plans on this page.</p>}
      {(planAfter || plans.length > FEE_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Published fee plan pages">
        {planAfter && <Link className="button secondary" href={url}>First plan page</Link>}
        {plans.length > FEE_PAGE_SIZE && <Link className="button secondary" href={url + '?' + new URLSearchParams({ planAfter: plans[FEE_PAGE_SIZE - 1].id })}>Next plan page</Link>}
      </nav>}
    </section> : !selected.published ? <section className="panel"><h2>Fee plan is not published</h2>
      <p className="hint">A published fee plan is required to generate a draft.</p></section> : <>
      {canReadStudents && !candidates.length ? <section className="panel"><h2>No students are listed on this page</h2>
        <p className="hint">A student placement is required before an invoice draft can be created.</p></section> :
        <GenerateDraftForm key={selected.id + ':' + studentCursor.data} schoolId={school.id} plan={selected}
          candidates={canReadStudents ? candidates.slice(0, DIRECTORY_LIMIT) : null} />}
      {canReadStudents && (studentCursor.data || candidates.length > DIRECTORY_LIMIT) && <nav className="workspace-tools academic-pages" aria-label="Student pages">
        {studentCursor.data && <Link className="button secondary" href={chosen(selected.id)}>First student page</Link>}
        {candidates.length > DIRECTORY_LIMIT && <Link className="button secondary"
          href={chosen(selected.id, candidates[DIRECTORY_LIMIT - 1].studentNumber)}>Next student page</Link>}
      </nav>}
    </>}
  </FeeFrame>;
}
