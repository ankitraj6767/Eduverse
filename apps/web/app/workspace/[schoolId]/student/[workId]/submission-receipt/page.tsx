import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { HOMEWORK_PAGE } from '../../../../../../lib/homework-contracts';
import { studentAssignmentFingerprint } from '../../../../../../lib/student-feedback-api';
import { studentSubmissionReceiptQuery, studentSubmissionReceiptRoute } from '../../../../../../lib/student-feedback-contracts';
import { isOrderedOwnHomeworkPage, ownHomework, ownHomeworkAnswer, ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';
import styles from '../../../homework/homework.module.css';

export const metadata: Metadata = {
  title: 'Homework submission receipt', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

function receiptRead<T>(request: Promise<T>) {
  return academicView(request.catch((error: unknown) => {
    if ((error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && ['TimeoutError', 'AbortError'].includes(error.name)) ||
        (error instanceof TypeError && error.message === 'fetch failed' && error.cause instanceof Error) ||
        error instanceof ZodError || error instanceof SyntaxError) return null;
    throw error;
  }));
}

export default async function HomeworkSubmissionReceipt({ params, searchParams }: {
  params: Promise<{ schoolId: string; workId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, workId } = await params;
  const id = schoolIdSchema.safeParse(workId);
  const query = studentSubmissionReceiptQuery.safeParse(await searchParams);
  if (!id.success || !query.success) notFound();
  const { after, assignment, revision } = query.data;
  const { school, token } = await signedSchool(schoolId);
  const base = '/workspace/' + school.id + '/student';
  const back = base + '?' + new URLSearchParams({ ...(after ? { after } : {}), work: id.data }) + '#written-answer';
  const retry = studentSubmissionReceiptRoute(base, id.data, assignment, revision, after);

  const student = await receiptRead(ownStudent(token, school.id));
  const list = student ? await receiptRead(ownHomework(token, school.id, after)) : null;
  const matching = list?.filter((item) => item.id === id.data);
  const selected = list?.slice(0, HOMEWORK_PAGE).find((item) => item.id === id.data);
  if (list && (!selected || matching?.length !== 1)) notFound();
  const ordered = list !== null && isOrderedOwnHomeworkPage(list, after);
  const expected = ordered && selected && selected.submissionRevision === revision &&
    studentAssignmentFingerprint(selected) === assignment;
  const saved = expected ? await receiptRead(ownHomeworkAnswer(token, school.id, id.data)) : undefined;
  const verified = saved?.revision === revision ? saved : undefined;
  const unavailable = !ordered || saved === null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Homework submission receipt">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to this assignment</a></p>
    <section className={'panel ' + styles.panel} aria-labelledby="written-submission-proof">
      <h2 id="written-submission-proof">Recorded submission</h2>
      {unavailable ? <>
        <p role="status">Could not verify this saved submission. No answer is shown.</p>
        <a className="button secondary" href={retry}>Retry this exact receipt</a>
      </> : verified && selected ? <>
        <h3>{selected.title}</h3>
        <p>Submitted at <time dateTime={verified.submittedAt}>{new Date(verified.submittedAt).toISOString()}</time> (UTC) · Version {verified.revision}</p>
        <p className={styles.instructions}>{verified.answer}</p>
        <p>This is the answer saved by the school, not an unsaved draft or a record of teacher review.</p>
      </> : <p>This link no longer matches the current assignment and saved version. Return to the assignment to check the current submission.</p>}
    </section>
  </HomeworkFrame>;
}
