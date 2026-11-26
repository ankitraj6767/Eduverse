import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { reportCardCohorts, reportCardRoster } from '../../../../lib/report-card-discovery-api';
import { REPORT_CARD_COHORT_PAGE, REPORT_CARD_ROSTER_PAGE, reportCardDiscoveryQuery, reportCardDiscoveryUrl } from '../../../../lib/report-card-discovery-contracts';
import { REPORT_CARD_DRAFT, reportCardDraftUrl } from '../../../../lib/report-card-draft-contracts';
import { HomeworkFrame } from '../homework/frame';
import styles from './[yearId]/[termId]/[studentId]/draft.module.css';

export const metadata: Metadata = { title: 'Report card drafts', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

export default async function ReportCardDiscovery({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = reportCardDiscoveryQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { cohort, cohortAfter, after } = query.data;
  const { school, token } = await signedSchool((await params).schoolId);
  if (!school.permissions.includes(REPORT_CARD_DRAFT)) notFound();

  const cohorts = await academicView(reportCardCohorts(token, school.id, cohortAfter));
  const visibleCohorts = cohorts.slice(0, REPORT_CARD_COHORT_PAGE);
  const lastCohort = visibleCohorts.at(-1);
  const selected = cohort ? visibleCohorts.find((item) => item.cursor === cohort) : undefined;
  if (cohort && !selected) notFound();

  const roster = selected ? await academicView(reportCardRoster(token, school.id, selected, after)) : [];
  const visibleRoster = roster.slice(0, REPORT_CARD_ROSTER_PAGE);
  const lastStudent = visibleRoster.at(-1);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report card drafts">
    <p className="lead">Choose an available class and term, then open one student’s private draft.</p>
    {selected ? <section className={'panel ' + styles.panel} aria-labelledby="report-roster-heading">
      <p><Link className="text-link" href={reportCardDiscoveryUrl(school.id, { cohortAfter })} prefetch={false}>Back to class and term choices</Link></p>
      <h2 id="report-roster-heading">{selected.classLabel} · Section {selected.section}</h2>
      <p className="hint">{selected.yearLabel} · {selected.termLabel}</p>
      {visibleRoster.length ? <ul className={styles.list}>{visibleRoster.map(({ studentId, studentName }) => <li className={styles.item} key={studentId}>
        <strong>{studentName}</strong>
        <Link className="text-link" aria-label={'Open report draft for ' + studentName}
          href={reportCardDraftUrl({ schoolId: school.id, yearId: selected.yearId, termId: selected.termId, studentId })} prefetch={false}>Open private report draft</Link>
      </li>)}</ul> : <p className="hint">No students are available for this class and term on this page.</p>}
      {(after || (lastStudent && roster.length > REPORT_CARD_ROSTER_PAGE)) && <nav className="pagination" aria-label="Report-card roster pages">
        {after && <Link className="button secondary" href={reportCardDiscoveryUrl(school.id, { cohort, cohortAfter })} prefetch={false}>First page</Link>}
        {lastStudent && roster.length > REPORT_CARD_ROSTER_PAGE && <Link className="button secondary"
          href={reportCardDiscoveryUrl(school.id, { cohort, cohortAfter, after: lastStudent.studentId })} prefetch={false}>Next page</Link>}
      </nav>}
    </section> : <section className={'panel ' + styles.panel} aria-labelledby="report-cohort-heading">
      <h2 id="report-cohort-heading">Available classes and terms</h2>
      {visibleCohorts.length ? <ul className={styles.list}>{visibleCohorts.map((item) => <li className={styles.item} key={item.cursor}>
        <strong>{item.classLabel} · Section {item.section}</strong>
        <p className="hint">{item.yearLabel} · {item.termLabel}</p>
        <Link className="text-link" aria-label={'View roster for ' + item.classLabel + ', ' + item.termLabel + ', ' + item.yearLabel}
          href={reportCardDiscoveryUrl(school.id, { cohort: item.cursor, cohortAfter })} prefetch={false}>View class roster</Link>
      </li>)}</ul> : <p className="hint">No available classes and terms are listed on this page.</p>}
      {(cohortAfter || (lastCohort && cohorts.length > REPORT_CARD_COHORT_PAGE)) && <nav className="pagination" aria-label="Report-card class and term pages">
        {cohortAfter && <Link className="button secondary" href={reportCardDiscoveryUrl(school.id)} prefetch={false}>First page</Link>}
        {lastCohort && cohorts.length > REPORT_CARD_COHORT_PAGE && <Link className="button secondary"
          href={reportCardDiscoveryUrl(school.id, { cohortAfter: lastCohort.cursor })} prefetch={false}>Next page</Link>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
