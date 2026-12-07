import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { HOMEWORK_PAGE } from '../../../../../../lib/homework-contracts';
import { currentStudentFeedback, studentAssignmentFingerprint } from '../../../../../../lib/student-feedback-api';
import { studentFeedbackQuery, studentFeedbackRoute } from '../../../../../../lib/student-feedback-contracts';
import { isOrderedOwnHomeworkPage, ownHomework, ownHomeworkAnswer, ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';
import styles from '../../../homework/homework.module.css';

export const metadata: Metadata = { title: 'Assignment feedback', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

function feedbackRead<T>(request: Promise<T>) {
  return academicView(request.catch((error: unknown) => {
    if ((error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError') ||
        error instanceof ZodError || error instanceof SyntaxError) return null;
    throw error;
  }));
}
export default async function StudentFeedbackPage({params, searchParams}: {
  params: Promise<{schoolId: string; workId: string}>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const routing = await params;
  const id = schoolIdSchema.safeParse(routing.workId);
  const query = studentFeedbackQuery.safeParse(await searchParams);
  if (!id.success || !query.success) notFound();
  const {after, assignment, revision} = query.data;
  const {school, token} = await signedSchool(routing.schoolId);
  const base = '/workspace/' + school.id + '/student';
  const assignmentUrl = base + '?' + new URLSearchParams({work: id.data, ...(after ? { after } : {})});
  const retry = studentFeedbackRoute(base, id.data, assignment, revision, after);
  const student = await feedbackRead(ownStudent(token, school.id));
  const records = student ? await feedbackRead(ownHomework(token, school.id, after)) : null;
  const selected = records?.slice(0, HOMEWORK_PAGE).find((item) => item.id === id.data);
  if (records && (!selected || records.filter((item) => item.id === id.data).length !== 1)) notFound();

  const ordered = records !== null && isOrderedOwnHomeworkPage(records, after);
  const unchanged = ordered && selected && studentAssignmentFingerprint(selected) === assignment && selected.submissionRevision === revision;
  // Reproof of the same saved answer precedes each exact feedback read.
  const answer = unchanged ? await feedbackRead(ownHomeworkAnswer(token, school.id, id.data)) : undefined;
  const canView = unchanged && answer?.revision === revision;
  const view = canView ? await feedbackRead(currentStudentFeedback(token, school.id, id.data, revision)) : undefined;
  const unavailable = !ordered || answer === null || view === null || view?.kind === 'unverified';

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Assignment feedback">
    <RevalidatePrivatePage />
    <a className="text-link" href={assignmentUrl}>Back to assignment</a>
    <section className={'panel ' + styles.panel} aria-labelledby="current-feedback">
      <h2 id="current-feedback">{unavailable ? 'Feedback temporarily unavailable' : selected?.title}</h2>
      {unavailable ? <>
        <p role="status">Could not verify the released feedback for this answer. No feedback is shown.</p>
        <a className="button secondary" href={retry}>Retry this exact feedback</a>
      </> : !canView || view?.kind === 'changed' ? <p>The assignment or answer changed. Return to the assignment to view its current feedback.</p> :
        view?.kind === 'denied' ? <p>Feedback is not available with your current access.</p> :
        view?.kind === 'released' ? <>
          <p><strong>Score:</strong> {view.feedback.score} / {view.feedback.maxScore}</p>
          <h3>Teacher comment</h3>
          {view.feedback.comment.trim() ? <p className={styles.instructions}>{view.feedback.comment}</p> : <p>No written comment was released.</p>}
        </> : <p>No feedback has been released for this version of your answer.</p>}
    </section>
  </HomeworkFrame>;
}
