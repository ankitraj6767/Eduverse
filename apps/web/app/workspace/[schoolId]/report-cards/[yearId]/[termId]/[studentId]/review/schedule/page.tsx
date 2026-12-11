import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../../lib/api';
import { key } from '../../../../../../../../../lib/auth';
import { REPORT_CARD_DRAFT, reportCardScopeSchema } from '../../../../../../../../../lib/report-card-draft-contracts';
import { draftRosterSourceForTerm, withDraftRosterSource } from '../../../../../../../../../lib/report-card-discovery-contracts';
import { reviewedReport } from '../../../../../../../../../lib/report-card-review-api';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportCardReviewUrl } from '../../../../../../../../../lib/report-card-review-contracts';
import { openReportReviewReturn, withReportReviewReturn } from '../../../../../../../../../lib/report-card-review-return-ticket';
import { manualScheduleReleaseUrl, reportScheduleUrl } from '../../../../../../../../../lib/report-card-schedule-contracts';
import { reportSchedule, reportScheduleAvailable } from '../../../../../../../../../lib/report-card-schedule-api';
import { HomeworkFrame } from '../../../../../../homework/frame';
import styles from '../../draft.module.css';
import { ReleaseScheduleForms } from './forms';

export const metadata: Metadata = { title: 'Report release schedule', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

const statusText = { PENDING: 'Pending', CANCELLED: 'Cancelled', RELEASED: 'Released by schedule', BLOCKED: 'Blocked' };

export default async function ReportReleaseSchedule({ params, searchParams }: {
  params: Promise<{ schoolId: string; yearId: string; termId: string; studentId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const scope = reportCardScopeSchema.safeParse(await params);
  if (!scope.success) notFound();
  const { school, token } = await signedSchool(scope.data.schoolId);
  if (!school.permissions.includes(REPORT_CARD_PUBLISH) || !await academicView(reportScheduleAvailable(token, scope.data))) notFound();
  const [reviewed, schedule] = await Promise.all([
    academicView(reviewedReport(token, scope.data)),
    academicView(reportSchedule(token, scope.data)).catch((error: unknown) => {
      if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return undefined;
      throw error;
    }),
  ]);

  const query = await searchParams;
  const canDraft = school.permissions.includes(REPORT_CARD_DRAFT);
  // These same-term hints only restore navigation. The destination draft
  // verifies the current class before restoring the exact roster.
  const rosterSource = canDraft ? draftRosterSourceForTerm(query, scope.data.termId) : undefined;
  const ticket = !canDraft && typeof query.reviewRoster === 'string' ? query.reviewRoster : undefined;
  const verifiedReturn = ticket && await openReportReviewReturn(key(), token, scope.data, ticket) ? ticket : undefined;
  const returnTo = (path: string) => withReportReviewReturn(withDraftRosterSource(path, rosterSource), verifiedReturn);
  const reviewUrl = returnTo(reportCardReviewUrl(scope.data));
  if (schedule === undefined) {
    const retryUrl = returnTo(reportScheduleUrl(scope.data));
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report release schedule">
      <p><Link className="text-link" href={reviewUrl} prefetch={false}>Back to report card review</Link></p>
      <section className={'panel ' + styles.panel} aria-labelledby="schedule-unavailable">
        <h2 id="schedule-unavailable">Could not check the release schedule</h2>
        <p role="status">Reload to check its current state before making changes.</p>
        <p><a className="button secondary" href={retryUrl}>Reload schedule</a></p>
      </section>
    </HomeworkFrame>;
  }
  const pendingVersion = schedule?.state === 'PENDING' ? schedule.cardVersion : null;
  const alreadyReleased = pendingVersion !== null && reviewed.review.releasedVersion === pendingVersion;
  const canReleaseNow = pendingVersion !== null && availableReviewActions(reviewed.review, reviewed.current.version, school.permissions)
    .some(({ action, version }) => action === 'RELEASE' && version === pendingVersion);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report release schedule">
    <p><Link className="text-link" href={reviewUrl} prefetch={false}>Back to report card review</Link></p>
    <p className="lead">{reviewed.current.content.studentName} · {reviewed.current.content.termLabel}</p>
    <p className="hint">A scheduled time is the earliest eligible release, not a guarantee. No notifications are sent.</p>
    <div className={styles.layout}>
      <section className={'panel ' + styles.panel} aria-labelledby="current-schedule-heading">
        <h2 id="current-schedule-heading">Schedule status</h2>
        {schedule ? <>
          <dl className={styles.totals}>
            <dt>Schedule status</dt><dd>{statusText[schedule.state]}</dd>
            <dt>Scheduled report version</dt><dd>Version {schedule.cardVersion}</dd>
            <dt>Current release in review</dt><dd>{reviewed.review.releasedVersion === null ? 'None' : 'Version ' + reviewed.review.releasedVersion}</dd>
            <dt>Eligible at</dt><dd><time dateTime={schedule.publishAt}>{schedule.publishAt}</time></dd>
            {schedule.processedAt && <><dt>Processed at</dt><dd><time dateTime={schedule.processedAt}>{schedule.processedAt}</time></dd></>}
          </dl>
          {schedule.state === 'RELEASED' && <p className="hint">A successful schedule does not establish whether linked users can currently view the report.</p>}
          {schedule.state === 'BLOCKED' && <p className="hint">The worker did not release this version. Check the current draft, approval, sources and permissions before scheduling again.</p>}
          {alreadyReleased && <p className="hint">Version {schedule.cardVersion} is already released in review. The pending schedule is a separate record.</p>}
          {canReleaseNow && <>
            <p className="hint">If this version needs to be shared sooner, use the review actions. Manual release does not wait for or cancel the pending schedule.</p>
            <p><Link className="button secondary" href={returnTo(manualScheduleReleaseUrl(scope.data, schedule.cardVersion, reviewed.review.reviewRevision))} prefetch={false}>
              Open manual release review for version {schedule.cardVersion}
            </Link></p>
          </>}
          {pendingVersion !== null && !alreadyReleased && (reviewed.current.version !== pendingVersion ||
              reviewed.review.approvedVersion !== pendingVersion) &&
            <p className="hint">The current review no longer matches this pending version. It can still be cancelled.</p>}
        </> : <p className="hint">There is no release schedule for this report card.</p>}
      </section>
      <ReleaseScheduleForms scope={scope.data} reviewed={reviewed} schedule={schedule} />
    </div>
  </HomeworkFrame>;
}
