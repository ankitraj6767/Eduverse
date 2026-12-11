import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../../lib/academic-view';
import { key } from '../../../../../../../../lib/auth';
import { canReviewReleasedReportSources, releasedReportReviewPath } from '../../../../../../../../lib/report-card-source-review-contracts';
import { sealReportSourceReview } from '../../../../../../../../lib/report-card-source-review-ticket';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT, reportCardDraftUrl, reportCardScopeSchema } from '../../../../../../../../lib/report-card-draft-contracts';
import { draftRosterSourceForTerm, reportCardDiscoveryUrl, withDraftRosterSource } from '../../../../../../../../lib/report-card-discovery-contracts';
import { isReportReviewReadUnavailable, reviewedReport } from '../../../../../../../../lib/report-card-review-api';
import { openReportReviewReturn, withReportReviewReturn } from '../../../../../../../../lib/report-card-review-return-ticket';
import { availableReviewActions, REPORT_CARD_PUBLISH, REPORT_CARD_REVIEW_READ, reportCardReviewUrl } from '../../../../../../../../lib/report-card-review-contracts';
import { reportScheduleAvailable } from '../../../../../../../../lib/report-card-schedule-api';
import { manualScheduleReleaseQuery, reportScheduleUrl } from '../../../../../../../../lib/report-card-schedule-contracts';
import { HomeworkFrame } from '../../../../../homework/frame';
import { ReportDraftSnapshot } from '../snapshot';
import styles from '../draft.module.css';
import { ReportReviewForm } from './form';

export const metadata: Metadata = { title: 'Review report card', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

export default async function ReportCardReview({ params, searchParams }: {
  params: Promise<{ schoolId: string; yearId: string; termId: string; studentId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const scope = reportCardScopeSchema.safeParse(await params);
  if (!scope.success) notFound();
  const { school, token } = await signedSchool(scope.data.schoolId);
  if (!REPORT_CARD_REVIEW_READ.some((key) => school.permissions.includes(key))) notFound();
  const query = await searchParams;
  const wantsManual = query.scheduleVersion !== undefined || query.scheduleReviewRevision !== undefined;
  const handoff = wantsManual ? manualScheduleReleaseQuery.safeParse(query) : null;
  if (handoff && !handoff.success) notFound();
  const report = await academicView(reviewedReport(token, scope.data)).catch((error: unknown) => {
    if (isReportReviewReadUnavailable(error)) return null;
    throw error;
  });
  const canDraft = school.permissions.includes(REPORT_CARD_DRAFT);
  // Review does not carry an authoritative class ID. Relay same-term navigation
  // only; the destination draft still verifies the current class before using it.
  const rosterSource = canDraft ? draftRosterSourceForTerm(query, scope.data.termId) : undefined;
  const reviewRosterTicket = !canDraft && typeof query.reviewRoster === 'string' ? query.reviewRoster : undefined;
  const reviewRoster = reviewRosterTicket ? await openReportReviewReturn(key(), token, scope.data, reviewRosterTicket) : null;
  const verifiedReturn = reviewRoster ? reviewRosterTicket : undefined;
  // A manual reload checks the current report independently of the original
  // action handoff, while retaining only the allowed return navigation.
  const reloadHref = withReportReviewReturn(withDraftRosterSource(reportCardReviewUrl(scope.data), rosterSource), verifiedReturn);
  const back = canDraft ? withDraftRosterSource(reportCardDraftUrl(scope.data), rosterSource) :
    reportCardDiscoveryUrl(school.id, reviewRoster ?? {});
  if (!report) {
    const retry = reportCardReviewUrl(scope.data) + (handoff?.success ? '?' + new URLSearchParams({
      scheduleVersion: String(handoff.data.scheduleVersion), scheduleReviewRevision: String(handoff.data.scheduleReviewRevision),
    }) : '');
    const exactRetry = withReportReviewReturn(withDraftRosterSource(retry, rosterSource), verifiedReturn);
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Review report card">
      <section className={'panel ' + styles.panel} aria-labelledby="report-review-unavailable">
        <h2 id="report-review-unavailable">Review status temporarily unavailable</h2>
        <p id="report-review-unavailable-detail" role="status">We couldn’t check this report’s current draft or review status. No review actions are shown.</p>
        <p><a className="button secondary" aria-describedby="report-review-unavailable-detail" href={exactRetry}>Try checking report review again</a></p>
      </section>
    </HomeworkFrame>;
  }
  const { current, review } = report;
  const canPublish = school.permissions.includes(REPORT_CARD_PUBLISH);
  const oldHandoff = handoff?.success && (handoff.data.scheduleVersion !== current.version ||
    handoff.data.scheduleReviewRevision !== review.reviewRevision ||
    !availableReviewActions(review, current.version, school.permissions).some(({ action, version }) =>
      action === 'RELEASE' && version === handoff.data.scheduleVersion));
  const schedulingEnabled = canPublish && await reportScheduleAvailable(token, scope.data).catch(() => false);
  const releasedVersion = review.releasedVersion;
  const sourceReviewLink = releasedVersion !== null && canReviewReleasedReportSources(school.permissions)
    ? await sealReportSourceReview(key(),token,{...scope.data,version:releasedVersion})
      .then((selection)=>withReportReviewReturn(
        withDraftRosterSource(releasedReportReviewPath(scope.data,selection), rosterSource), verifiedReturn)).catch(()=>null)
    : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Review report card">
    <p className="lead">Review the latest immutable draft and its approval and release status.</p>
    <p><Link className="text-link" href={back}
      prefetch={false}>{canDraft ? 'Back to report card draft' : reviewRoster ? 'Back to class report roster' : 'Back to report card review list'}</Link></p>
    {schedulingEnabled && <p><Link className="button secondary" href={withReportReviewReturn(withDraftRosterSource(reportScheduleUrl(scope.data), rosterSource), verifiedReturn)} prefetch={false}>Manage release schedule</Link></p>}
    <div className={styles.layout}>
      <section className={'panel ' + styles.panel} aria-labelledby="report-review-status">
        <h2 id="report-review-status">Review status</h2>
        <dl className={styles.totals}>
          <dt>Current draft</dt><dd>Version {current.version}</dd>
          <dt>Approved</dt><dd>{review.approvedVersion === null ? 'None' : 'Version ' + review.approvedVersion}</dd>
          <dt>Released</dt><dd>{review.releasedVersion === null ? 'None' : 'Version ' + review.releasedVersion}</dd>
        </dl>
        {review.releasedVersion !== null && review.releasedVersion !== current.version && <p className="hint">Version {review.releasedVersion} remains released. The newer draft is not yet shared.</p>}
        {sourceReviewLink && <p><a className="button secondary" href={sourceReviewLink}>Review sources for released version {releasedVersion}</a></p>}
      </section>
      <ReportDraftSnapshot draft={current} />
      {oldHandoff ? <section className={'panel ' + styles.panel} aria-labelledby="report-review-action-title">
        <h2 id="report-review-action-title">This release handoff needs a fresh review</h2>
        <p role="status">This link no longer identifies the same releasable version. No action was taken.</p>
        <Link className="button secondary" href={reloadHref}
          prefetch={false}>Open latest report review</Link>
      </section> : <ReportReviewForm scope={scope.data} report={report} canApprove={school.permissions.includes(REPORT_CARD_APPROVE)}
        canPublish={canPublish} reloadHref={reloadHref} />}
    </div>
  </HomeworkFrame>;
}
