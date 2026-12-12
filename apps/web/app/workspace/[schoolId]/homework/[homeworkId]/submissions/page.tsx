import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { homeworkUrl } from '../../../../../../lib/homework-contracts';
import { IncompleteSubmissionPage, NonAdvancingSubmissionPage, reviewFeedback, reviewSubmissions } from '../../../../../../lib/homework-review-api';
import {
  homeworkReviewScope, REVIEW_PAGE, reviewQuerySchema, reviewUrl, SUBMISSIONS_GRADE, SUBMISSIONS_READ,
} from '../../../../../../lib/homework-review-contracts';
import { HomeworkFrame, HomeworkPager } from '../../frame';
import styles from '../../homework.module.css';
import review from './review.module.css';
import { ReviewEditor } from './editor';

export const metadata: Metadata = { title: 'Review homework submissions', robots: { index: false, follow: false } };

export default async function ReviewPage({ params, searchParams }: {
  params: Promise<{ schoolId: string; homeworkId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, homeworkId } = await params;
  const { school, token } = await signedSchool(schoolId);
  if (!school.permissions.includes(SUBMISSIONS_READ)) notFound();
  const query = reviewQuerySchema.safeParse(await searchParams);
  if (!query.success) notFound();
  const { year, class: classId, after, student, homeworkAfter } = query.data;
  const scope = homeworkReviewScope.safeParse({ schoolId: school.id, homeworkId, yearId: year, classId });
  if (!scope.success) notFound();
  // The assignment catalogue and the submission roster advance independently.
  const currentReview = (cursor?: string, learner?: string) => reviewUrl(scope.data, cursor, learner, homeworkAfter);
  const rows = await academicView(reviewSubmissions(token, scope.data, after)).catch((cause: unknown) => {
    if (cause instanceof IncompleteSubmissionPage || cause instanceof NonAdvancingSubmissionPage) return null;
    throw cause;
  });
  if (rows === null) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Review homework submissions" caption={school.displayName}>
    <p><Link className="button secondary" href={homeworkUrl(scope.data, homeworkAfter)}>Back to class homework</Link></p>
    <section className={'panel ' + styles.panel} aria-labelledby="submission-page-unavailable">
      <h2 id="submission-page-unavailable">Submissions could not be verified</h2>
      <p role="alert">No answers or feedback are shown. Reload this review to check the same page again.</p>
      <a className="button secondary" href={currentReview(after, student)}>Reload this review</a>
    </section>
  </HomeworkFrame>;
  const pageRows = rows.slice(0, REVIEW_PAGE);
  const picked = pageRows.find(({ studentId }) => studentId === student);
  if (student && !picked) notFound();
  const last = pageRows.at(-1);
  const checkedFeedback = picked ? await academicView(reviewFeedback(token, scope.data, picked.studentId)).catch<undefined>((error: unknown) => {
    if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
      (error instanceof DOMException && error.name === 'TimeoutError')) return undefined;
    throw error;
  }) : null;
  const feedback = checkedFeedback ?? null;
  const isCurrent = picked?.revision === feedback?.submissionRevision;
  const reviewUnavailable = checkedFeedback === undefined || (picked && feedback && feedback.submissionRevision > picked.revision);
  const mayGrade = school.permissions.includes(SUBMISSIONS_GRADE);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Review homework submissions" caption={school.displayName}>
    <p className="lead">Private staff review. Select a student’s submission to view their answer and feedback.</p>
    <p><Link className="button secondary" href={homeworkUrl(scope.data, homeworkAfter)}>Back to class homework</Link></p>
    <div className={styles.layout + ' ' + review.reviewLayout}>
      <section className={'panel ' + styles.panel} aria-labelledby="submitted-answers">
        <h2 id="submitted-answers">Submitted answers</h2>
        {pageRows.length ? <ul className="academic-list">{pageRows.map((row) => <li key={row.studentId}>
          <div><strong>{row.studentName}</strong><p className="hint">Submission version {row.revision}</p></div>
          {picked?.studentId === row.studentId ? <span>Selected</span> : <Link className="button secondary"
            aria-label={'Review submission for ' + row.studentName} href={currentReview(after, row.studentId)}
            prefetch={false}>Review</Link>}
        </li>)}</ul> : <p className="hint">No answers are available on this page.</p>}
        <HomeworkPager first={after && currentReview()} next={rows.length > REVIEW_PAGE && last ? currentReview(last.studentId) : undefined} />
      </section>
      {picked && reviewUnavailable && <section className={'panel ' + styles.panel} aria-labelledby="submission-changed">
        <h2 id="submission-changed">Submission review needs a reload</h2>
        <p role="alert">{checkedFeedback === undefined
          ? 'Saved feedback could not be verified. No answer or feedback is shown. Reload this submission to check again.'
          : 'The answer and feedback could not be verified together. Reload this submission before grading or releasing feedback.'}</p>
        <a className="button secondary" href={currentReview(after, picked.studentId)}>Reload this submission</a>
      </section>}
      {picked && !reviewUnavailable && <section className={'panel ' + styles.panel + ' ' + review.fields} aria-labelledby="student-answer">
        <h2 id="student-answer">{picked.studentName}’s submission</h2>
        <div><p className="hint">Answer version {picked.revision} · Submitted <time dateTime={picked.submittedAt}>{picked.submittedAt}</time></p>
          <p className={review.answer}>{picked.answer}</p></div>
        <div><h3>Saved feedback</h3>
          {feedback ? <>
            <p>Score: <strong>{feedback.score} / {feedback.maxScore}</strong></p>
            <p className="hint">{isCurrent ? (feedback.published ? 'Released for answer version ' + feedback.submissionRevision + '.' : 'Draft, not visible to the student.') :
              'This feedback refers to an older answer version and is not visible on the current submission. Review the latest answer before saving a new draft.'}</p>
            {!!feedback.comment && <p className={review.answer}>{feedback.comment}</p>}
          </> : <p className="hint">No feedback saved.</p>}
        </div>
        {mayGrade ? <ReviewEditor key={picked.studentId + ':' + picked.revision} scope={scope.data}
          student={picked.studentId} revision={picked.revision} feedback={feedback} /> : <p className="hint">You have read-only review access.</p>}
      </section>}
    </div>
  </HomeworkFrame>;
}
