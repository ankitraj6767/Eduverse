import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { HOMEWORK_PAGE } from '../../../../../../lib/homework-contracts';
import { currentStudentFeedback, studentAssignmentFingerprint } from '../../../../../../lib/student-feedback-api';
import { studentFeedbackQuery } from '../../../../../../lib/student-feedback-contracts';
import { ownHomework, ownHomeworkAnswer, ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';

export const metadata: Metadata = { title: 'Assignment feedback', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';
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
  await academicView(ownStudent(token, school.id));
  const selected = (await academicView(ownHomework(token, school.id, after)))
    .slice(0, HOMEWORK_PAGE).find((item) => item.id === id.data);
  if (!selected) notFound();

  const assignmentUrl = '/workspace/' + school.id + '/student?' + new URLSearchParams({work: selected.id, ...(after ? { after } : {})});
  const unchanged = studentAssignmentFingerprint(selected) === assignment && selected.submissionRevision === revision;
  // If a revision changed between the list snapshot and exact answer proof, the feedback endpoint is not called.
  const answer = unchanged ? await academicView(ownHomeworkAnswer(token, school.id, selected.id)) : undefined;
  const canView = unchanged && answer?.revision === revision;
  const view = canView ? await academicView(currentStudentFeedback(token, school.id, selected.id, revision)) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Assignment feedback">
    <a className="text-link" href={assignmentUrl}>Back to assignment</a>
    <section className={'panel ' + styles.panel} aria-labelledby="current-feedback">
      <h2 id="current-feedback">{selected.title}</h2>
      {!canView || view?.kind === 'changed' ? <p>The assignment or answer changed. Return to the assignment to view its current feedback.</p> :
        view?.kind === 'denied' ? <p>Feedback is not available with your current access.</p> :
        view?.kind === 'unverified' ? <p role="status">Could not verify the released feedback for this answer. Return to the assignment to check again.</p> :
        view?.kind === 'released' ? <>
          <p><strong>Score:</strong> {view.feedback.score} / {view.feedback.maxScore}</p>
          <h3>Teacher comment</h3>
          {view.feedback.comment.trim() ? <p className={styles.instructions}>{view.feedback.comment}</p> : <p>No written comment was released.</p>}
        </> : <p>No feedback has been released for this version of your answer.</p>}
    </section>
  </HomeworkFrame>;
}
