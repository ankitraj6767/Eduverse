import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { reportCardCohorts, reportCardRoster, UnverifiedStaffReportPage } from '../../../../lib/report-card-discovery-api';
import { canPreviewPlacementReport, exactPlacementReportContext, hasCurrentReportPlacement, openPlacementReport, placementReportChoices, placementReportCohorts, placementReportToken, placementReportUrl } from '../../../../lib/placement-report-preview';
import { REPORT_CARD_COHORT_PAGE, REPORT_CARD_ROSTER_PAGE, reportCardDiscoveryQuery, reportCardDiscoveryUrl, withDraftRosterSource } from '../../../../lib/report-card-discovery-contracts';
import { REPORT_CARD_DRAFT, reportCardDraftUrl } from '../../../../lib/report-card-draft-contracts';
import { REPORT_CARD_REVIEW_READ, reportCardReviewUrl } from '../../../../lib/report-card-review-contracts';
import { sealReportReviewReturn } from '../../../../lib/report-card-review-return-ticket';
import { HomeworkFrame } from '../homework/frame';
import styles from './[yearId]/[termId]/[studentId]/draft.module.css';

export const metadata: Metadata = { title: 'Report card drafts', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

async function verifiedDiscoveryPage<T>(read: Promise<T>) {
  try { return await academicView(read); }
  catch (error) {
    if (error instanceof UnverifiedStaffReportPage || error instanceof TypeError ||
        (error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && ['TimeoutError', 'AbortError'].includes(error.name))) return null;
    throw error;
  }
}

export default async function ReportCardDiscovery({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const raw = await searchParams;
  const query = reportCardDiscoveryQuery.safeParse(raw);
  const fromPlacement = placementReportToken.optional().safeParse(raw.reportPlacement);
  if (!query.success || !fromPlacement.success || (fromPlacement.data &&
      Object.keys(raw).some((name) => !['reportPlacement', 'cohort', 'cohortAfter'].includes(name)))) notFound();
  const { cohort, cohortAfter, after } = query.data;
  const { school, token } = await signedSchool((await params).schoolId);
  const canDraft = school.permissions.includes(REPORT_CARD_DRAFT);
  if (!REPORT_CARD_REVIEW_READ.some((key) => school.permissions.includes(key))) notFound();
  const selection = fromPlacement.data;
  if (selection) {
    if (!canPreviewPlacementReport(school.permissions)) notFound();
    const placement = await openPlacementReport(key(), token, school.id, selection);
    if (!placement) notFound();
    const handoff = (options?: Parameters<typeof placementReportUrl>[2]) => placementReportUrl(school.id, selection, options);
    const verified = await (async () => {
      if (!await academicView(hasCurrentReportPlacement(token, placement))) notFound();
      const page = await academicView(placementReportCohorts(token, school.id, cohortAfter));
      if (!page) notFound();
      const { choices, next } = placementReportChoices(placement, page);
      const selected = cohort ? choices.find((item) => item.cursor === cohort) : undefined;
      if (cohort && !selected) notFound();
      const target = selected ? await academicView(exactPlacementReportContext(token, placement, selected.termId)) : null;
      if (selected && !target) notFound();
      return { choices, next, selected, target };
    })().catch((error: unknown) => {
      if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    });
    if (!verified) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting"
      title="Report placement check temporarily unavailable">
      <section className={'panel ' + styles.panel} aria-labelledby="report-placement-unavailable">
        <h2 id="report-placement-unavailable">Could not verify the report context</h2>
        <p role="status">No report details are shown. No draft was opened, saved, or published.</p>
        <Link className="button secondary" href={handoff({ cohort, cohortAfter })} prefetch={false}>Retry this report placement check</Link>
      </section>
    </HomeworkFrame>;
    const { choices, next, selected, target } = verified;
    const draftEntry = selected && target ? reportCardDraftUrl({
      schoolId: school.id, yearId: placement.year, termId: selected.termId, studentId: placement.student,
    }) + '?' + new URLSearchParams({ reportPlacement: selection }) : null;

    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report-card placement check">
      <p className="lead">Check which term belongs to the recorded placement before opening the regular report workflow.</p>
      {selected && target ? <section className={'panel ' + styles.panel} aria-labelledby="placement-report-verified">
        <h2 id="placement-report-verified">Verified report context</h2>
        <p><strong>{target.studentName}</strong> · {target.classLabel} · Section {target.section}</p>
        <p>{selected.yearLabel} · {target.termLabel}</p>
        <p className="hint"><time dateTime={target.startsOn}>{target.startsOn}</time> to <time dateTime={target.endsOn}>{target.endsOn}</time></p>
        <p className="hint">This is a read-only check. No draft was opened, saved, or published.</p>
        <nav className="pagination" aria-label="Placement report options">
          {draftEntry && <Link className="button secondary" href={draftEntry} prefetch={false} referrerPolicy="no-referrer">
            Continue to the exact report draft
          </Link>}
          <Link className="button secondary" href={handoff({ cohortAfter })} prefetch={false}>Choose another term</Link>
          <Link className="button secondary" href={reportCardDiscoveryUrl(school.id, { cohort, cohortAfter })} prefetch={false}>Leave this check and open the regular class report roster</Link>
        </nav>
      </section> : <section className={'panel ' + styles.panel} aria-labelledby="placement-report-terms">
        <h2 id="placement-report-terms">Choose a term for this placement</h2>
        {choices.length ? <ul className={styles.list}>{choices.map((item) => <li className={styles.item} key={item.cursor}>
          <strong>{item.termLabel}</strong><p className="hint">{item.yearLabel} · {item.classLabel} · Section {item.section}</p>
          <Link className="text-link" href={handoff({ cohort: item.cursor, cohortAfter })} prefetch={false}
            aria-label={`Check report context for ${item.termLabel}`}>Check report context</Link>
        </li>)}</ul> : <p className="hint">No terms for this placement are shown on this page.</p>}
        {(cohortAfter || next) && <nav className="pagination" aria-label="Placement report term pages">
          {cohortAfter && <Link className="button secondary" href={handoff()} prefetch={false}>First page</Link>}
          {next && <Link className="button secondary" href={handoff({ cohortAfter: next })} prefetch={false}>Next page</Link>}
        </nav>}
        <p><Link className="text-link" href={reportCardDiscoveryUrl(school.id)} prefetch={false}>Leave this check and open regular report cards</Link></p>
      </section>}
    </HomeworkFrame>;
  }

  const unverified = (stage: 'classes' | 'roster') =>
    <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting"
        title="Report-card selection temporarily unavailable">
      <section className={'panel ' + styles.panel} aria-labelledby="report-discovery-unavailable">
        <h2 id="report-discovery-unavailable">{stage === 'classes' ? 'Class and term choices could not be verified' : 'Class report roster could not be verified'}</h2>
        <p role="status">No report was opened or changed. Retry to check this same page.</p>
        <Link className="button secondary" href={reportCardDiscoveryUrl(school.id, query.data)} prefetch={false}>Retry this exact report-card page</Link>
      </section>
    </HomeworkFrame>;

  const cohorts = await verifiedDiscoveryPage(reportCardCohorts(token, school.id, cohortAfter));
  if (cohorts === null) return unverified('classes');
  const visibleCohorts = cohorts.slice(0, REPORT_CARD_COHORT_PAGE);
  const lastCohort = visibleCohorts.at(-1);
  const selected = cohort ? visibleCohorts.find((item) => item.cursor === cohort) : undefined;
  if (cohort && !selected) notFound();

  const roster = selected ? await verifiedDiscoveryPage(reportCardRoster(token, school.id, selected, after)) : [];
  if (roster === null) return unverified('roster');
  const visibleRoster = roster.slice(0, REPORT_CARD_ROSTER_PAGE);
  const lastStudent = visibleRoster.at(-1);
  const rows = selected ? await Promise.all(visibleRoster.map(async (row) => {
    const scope = { schoolId: school.id, yearId: selected.yearId, termId: selected.termId, studentId: row.studentId };
    if (canDraft) return {...row, href:withDraftRosterSource(reportCardDraftUrl(scope), { cohort, cohortAfter, after })};
    const review = reportCardReviewUrl(scope);
    // Discovery, not the review URL, has this class authorized and in scope.
    try {
      const reviewRoster = await sealReportReviewReturn(key(), token, scope, { cohort, cohortAfter, after });
      return {...row, href:review + '?' + new URLSearchParams({reviewRoster})};
    } catch {
      return {...row, href:review};
    }
  })) : [];

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title={canDraft ? 'Report card drafts' : 'Report card review'}>
    <p className="lead">{canDraft ? 'Choose an available class and term, then open one student’s private draft.' :
      'Choose a class and term to review an existing private report card.'}</p>
    {selected ? <section className={'panel ' + styles.panel} aria-labelledby="report-roster-heading">
      <p><Link className="text-link" href={reportCardDiscoveryUrl(school.id, { cohortAfter })} prefetch={false}>Back to class and term choices</Link></p>
      <h2 id="report-roster-heading">{selected.classLabel} · Section {selected.section}</h2>
      <p className="hint">{selected.yearLabel} · {selected.termLabel}</p>
      {visibleRoster.length ? <ul className={styles.list}>{rows.map(({ studentId, studentName, href }) => {
        return <li className={styles.item} key={studentId}>
          <strong>{studentName}</strong>
          <Link className="text-link" aria-label={(canDraft ? 'Open report draft for ' : 'Review report card for ') + studentName}
            href={href} prefetch={false}>
            {canDraft ? 'Open private report draft' : 'Review report card'}
          </Link>
        </li>;
      })}</ul> : <p className="hint">{canDraft ? 'No students are available for this class and term on this page.' :
        'No private drafts are available for review on this page.'}</p>}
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
        <Link className="text-link" aria-label={`View class roster: ${item.classLabel}, Section ${item.section}, ${item.termLabel}, ${item.yearLabel}`}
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
