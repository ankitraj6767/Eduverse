import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicClasses, academicYears } from '../../../../../lib/api';
import { academicView } from '../../../../../lib/academic-view';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../../lib/contracts';
import { FEES_ISSUE } from '../../../../../lib/fee-invoice-contracts';
import { FEES_READ, showMinorAmount } from '../../../../../lib/fee-plan-contracts';
import { feePlan, feePlanReadUnavailable } from '../../../../../lib/fee-plans';
import { feeAccess } from '../access';
import { FeeFrame } from '../frame';
import { FeePublication } from './publication';

export const metadata: Metadata = { title: 'Fee plan', robots: { index: false, follow: false } };

export default async function FeePlanDetail({ params }: { params: Promise<{ schoolId: string; planId: string }> }) {
  const route = await params;
  const id = schoolIdSchema.safeParse(route.planId);
  if (!id.success) notFound();
  const { school, token, canManage, url } = await feeAccess(route.schoolId);
  const detail = await academicView(feePlan(token, school.id, id.data)).catch((cause: unknown) => {
    if (feePlanReadUnavailable(cause)) return null;
    throw cause;
  });
  if (!detail) return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Fee plan" detail>
    <section className="panel" aria-labelledby="fee-plan-unverified">
      <h2 id="fee-plan-unverified">Current fee plan not verified</h2>
      <p role="alert">The current fee plan could not be verified. No amounts or publication actions are shown.</p>
      <p><a className="button secondary" href={url + '/' + id.data}>Check this exact fee plan again</a></p>
    </section>
  </FeeFrame>;
  const { plan, lines, totalMinor } = detail;
  const academic = school.permissions.includes(ACADEMICS_READ);
  const year = academic ? (await academicView(academicYears(token, school.id))).find((item) => item.id === plan.yearId) : undefined;
  const classRecord = year && plan.classId ?
    (await academicView(academicClasses(token, school.id, year.id))).find((item) => item.id === plan.classId) : undefined;
  const amount = (minor: number) => showMinorAmount(minor, plan.currencyMinorDigits, plan.currency);
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title={plan.label} detail>
    <p className="lead">This plan is a fixed fee schedule. It does not charge families or collect money.</p>
    {plan.published && [FEES_READ, FEES_ISSUE].every((key) => school.permissions.includes(key)) &&
      <nav className="workspace-tools" aria-label="Fee plan invoice tools"><Link className="button secondary"
        href={'/workspace/' + school.id + '/fees/invoices/new?' + new URLSearchParams({ plan: plan.id })}>Generate invoice draft</Link></nav>}
    <div className="academic-layout">
      <section className="panel" aria-labelledby="fee-summary"><h2 id="fee-summary">Fee schedule summary</h2>
        <p><strong>Total:</strong> {amount(totalMinor)}</p>
        <p><strong>Academic year:</strong> {year?.label ?? 'Linked year'}</p>
        <p><strong>Class:</strong> {classRecord ? classRecord.label + ' · ' + classRecord.section : plan.classId ? 'Linked class' : 'All classes in the year'}</p>
        {!canManage && <p className="hint">{plan.published ? 'Published for staff use.' : 'Unpublished draft.'} Your account can view this plan but cannot change publication.</p>}
      </section>
      {canManage && <FeePublication schoolId={school.id} summary={plan} />}
    </div>
    <section className="panel attendance-roster" aria-labelledby="fee-lines"><h2 id="fee-lines">Installments</h2>
      <div className="table-scroll academic-table" tabIndex={0} role="region" aria-label="Fee installment table">
        <table><thead><tr><th scope="col">Installment</th><th scope="col">Due date</th><th scope="col">Amount</th></tr></thead>
          <tbody>{lines.map((line, index) => <tr key={index}><td>{line.label}</td>
            <td><time dateTime={line.dueOn}>{line.dueOn}</time></td><td>{amount(line.amountMinor)}</td></tr>)}</tbody></table>
      </div>
    </section>
  </FeeFrame>;
}
