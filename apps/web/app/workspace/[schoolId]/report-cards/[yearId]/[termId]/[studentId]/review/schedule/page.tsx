import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../../../lib/academic-view';
import { reportCardScopeSchema } from '../../../../../../../../../lib/report-card-draft-contracts';
import { reviewedReport } from '../../../../../../../../../lib/report-card-review-api';
import { REPORT_CARD_PUBLISH, reportCardReviewUrl } from '../../../../../../../../../lib/report-card-review-contracts';
import { reportSchedule, reportScheduleAvailable } from '../../../../../../../../../lib/report-card-schedule-api';
import { HomeworkFrame } from '../../../../../../homework/frame';
import styles from '../../draft.module.css';
import { ReleaseScheduleForms } from './forms';

export const metadata: Metadata = { title: 'Report release schedule', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

const statusText = { PENDING: 'Pending', CANCELLED: 'Cancelled', RELEASED: 'Released by schedule', BLOCKED: 'Blocked' };

export default async function ReportReleaseSchedule({ params }: {
  params: Promise<{ schoolId: string; yearId: string; termId: string; studentId: string }>;
}) {
  const scope = reportCardScopeSchema.safeParse(await params);
  if (!scope.success) notFound();
  const { school, token } = await signedSchool(scope.data.schoolId);
  if (!school.permissions.includes(REPORT_CARD_PUBLISH) || !await academicView(reportScheduleAvailable(token, scope.data))) notFound();
  const [reviewed, schedule] = await Promise.all([
    academicView(reviewedReport(token, scope.data)), academicView(reportSchedule(token, scope.data)),
  ]);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report release schedule">
    <p><Link className="text-link" href={reportCardReviewUrl(scope.data)} prefetch={false}>Back to report card review</Link></p>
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
          {schedule.state === 'PENDING' && (reviewed.current.version !== schedule.cardVersion ||
              reviewed.review.approvedVersion !== schedule.cardVersion || reviewed.review.releasedVersion === schedule.cardVersion) &&
            <p className="hint">The current review no longer matches this pending version. It can still be cancelled.</p>}
        </> : <p className="hint">There is no release schedule for this report card.</p>}
      </section>
      <ReleaseScheduleForms scope={scope.data} reviewed={reviewed} schedule={schedule} />
    </div>
  </HomeworkFrame>;
}
