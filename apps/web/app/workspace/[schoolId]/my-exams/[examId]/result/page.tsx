import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { linkedChildren } from '../../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../../lib/guardian-contracts';
import { personalExams } from '../../../../../../lib/personal-exam-api';
import { PERSONAL_EXAM_PAGE, personalExamCalendarHeadingId } from '../../../../../../lib/personal-exam-contracts';
import { releasedExamResult } from '../../../../../../lib/personal-exam-result-api';
import { ownExamPrintUrl, personalExamResultUrl, pointsText, releasedExamPointsPercentage, resultQuerySchema } from '../../../../../../lib/personal-exam-result-contracts';
import { ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import { RetainedExamResultGuard } from './history-guard';

export const metadata: Metadata = { title: 'Released exam result', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

export default async function LinkedExamResult({ params, searchParams }: {
  params: Promise<{ schoolId: string; examId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, examId } = await params;
  const exam = schoolIdSchema.safeParse(examId);
  const parsed = resultQuerySchema.safeParse(await searchParams);
  if (!exam.success || !parsed.success) notFound();
  const query = parsed.data;
  const { school, token } = await signedSchool(schoolId);
  const base = '/workspace/' + school.id + '/my-exams';
  const calendarPage = query.after ? base + '?' + new URLSearchParams({ after: query.after }) : base;
  const canRetryLinkedProof = query.view === 'family' && query.child !== undefined;
  const readProof = <T,>(proof: Promise<T>) => proof.catch((error: unknown) => {
    // The calendar parser also uses 502 for malformed or incomplete responses.
    // Only a definite temporary transport problem may keep this selection.
    if (canRetryLinkedProof && ((error instanceof ApiError && error.status === 503) ||
        (error instanceof DOMException && error.name === 'TimeoutError'))) return undefined;
    throw error;
  });
  const retryProof = () => (
    <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private exam results" title="Released exam result">
      <p><a className="text-link" href={calendarPage}>Back to exam calendar</a></p>
      <section className={'panel ' + styles.panel} aria-labelledby="released-exam-title">
        <h2 id="released-exam-title">Could not check this released result</h2>
        <p role="alert">No result was shown. You can retry the same selection.</p>
        <a className="button secondary" href={personalExamResultUrl(school.id, exam.data, query)}>Retry this result</a>
      </section>
    </HomeworkFrame>
  );
  const profile = query.view === 'self' ? await academicView(ownStudent(token, school.id)) : null;
  const children = query.view === 'family' ? await readProof(academicView(linkedChildren(token, school.id, query.childAfter))) : null;
  if (children === undefined) return retryProof();
  const visibleChildren = children?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const emptyChildPage = query.view === 'family' && !!query.childAfter && !query.child && !visibleChildren.length;
  if (query.view === 'family' && !visibleChildren.length) {
    // A later chooser page can become empty as links change. A still-authorized
    // first page can recover navigation, never the missing child's result.
    if (!emptyChildPage || !(await academicView(linkedChildren(token, school.id, undefined, 1))).length) notFound();
  }
  const child = query.view === 'family' && query.child
    ? visibleChildren.find((item) => item.studentId === query.child)
    : undefined;
  if (query.view === 'family' && query.child && !child) notFound();

  // Check the actual calendar page again. The cursor is only a paging hint, not an access grant.
  const calendar = await readProof(academicView(personalExams(token, school.id, query.after)));
  if (calendar === undefined) return retryProof();
  const session = calendar.slice(0, PERSONAL_EXAM_PAGE).find((item) => item.id === exam.data);
  if (!session) notFound();

  const choice = (studentId?: string, childAfter?: string) => personalExamResultUrl(school.id, session.id, {
    view: 'family', after: query.after, child: studentId, childAfter,
  });
  const student = profile ?? child;
  const resultRead = student ? await academicView(releasedExamResult(token, school.id, session.id, child?.studentId))
    .then((result) => ({ kind: 'loaded' as const, result }))
    .catch((error: unknown) => {
      if ((error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return { kind: 'temporarily-unavailable' as const };
      throw error;
    }) : null;
  const temporaryFailure = resultRead?.kind === 'temporarily-unavailable';
  const result = resultRead?.kind === 'loaded' ? resultRead.result : null;
  const percentage = query.view === 'self' && result ? releasedExamPointsPercentage(result) : null;
  // Only a confirmed result carries the verified session position back to the calendar.
  const back = result ? calendarPage + '#' + personalExamCalendarHeadingId(session.id) : calendarPage;
  // A final native 404 is also returned after the learner or child link is lost.
  // Earlier profile and calendar reads do not reprove this exact result's scope.
  const selectedResultUnavailable = student !== undefined && result === null;
  const lastChild = visibleChildren.at(-1);
  const chooserNames = query.view === 'family' && !student
    ? visibleChildren.map(({ displayName }) => displayName.normalize('NFC').trim().replace(/\s+/gu, ' '))
    : [];
  const equalChooserNames = new Map<string, number>();
  for (const name of chooserNames) {
    const spoken = name.toLowerCase();
    equalChooserNames.set(spoken, (equalChooserNames.get(spoken) ?? 0) + 1);
  }

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private exam results" title="Released exam result"
    beforeMain={result ? <RetainedExamResultGuard /> : undefined}>
    <p><a className="text-link" href={back}>Back to exam calendar</a></p>
    <section className={'panel ' + styles.panel} aria-labelledby="released-exam-title">
      <h2 id="released-exam-title">{emptyChildPage ? 'No linked children on this page' :
        temporaryFailure ? 'Could not check this released result' : selectedResultUnavailable ? 'Result unavailable' : session.title}</h2>
      {!temporaryFailure && !selectedResultUnavailable && !emptyChildPage && <p className="hint">{session.subjectLabel} · <time dateTime={session.examOn}>{session.examOn}</time></p>}
      {emptyChildPage ? <>
        <p>Return to the first linked-child page to choose a child for this exam.</p>
        <a className="button secondary" href={choice()}>First linked-child page</a>
      </> : temporaryFailure ? <>
        <p role="alert">No result was shown. You can retry the same selection.</p>
        <a className="button secondary" href={personalExamResultUrl(school.id, session.id, query)}>Retry this result</a>
        {child && <a className="text-link" href={choice(undefined, query.childAfter)}>Choose a different child</a>}
      </> : student ? <>
        {!selectedResultUnavailable && <p>Result for <strong>{student.displayName}</strong></p>}
        {result ? <dl>
          <dt className="hint">Status</dt>
          <dd>{result.status === 'SCORED' ? 'Scored' : result.status === 'ABSENT' ? 'Absent' : 'Exempt'}</dd>
          {result.points !== null && <>
            <dt className="hint">Points</dt>
            <dd>{pointsText(result.points)} out of {pointsText(result.maximumPoints)}</dd>
          </>}
          {percentage !== null && <><dt className="hint">Percentage of exam points</dt><dd>{percentage}</dd></>}
          {result.gradeLabel && <><dt className="hint">Grade</dt><dd>{result.gradeLabel}</dd></>}
        </dl> : <p className="hint">No released result is available for this exam.</p>}
        {result&&query.view==='self'&&<p><a className="button secondary"
          href={ownExamPrintUrl(school.id,session.id,result.version,query.after)}>Open print view for my result</a></p>}
        {child && <a className="text-link" href={choice(undefined, query.childAfter)}>Choose a different child</a>}
      </> : <>
        <p className="hint">Choose a linked child to view their released result.</p>
        <ul className={styles.items}>{visibleChildren.map(({ studentId, displayName }, index) => {
          const name = chooserNames[index]!;
          const needsOrdinal = !name || (equalChooserNames.get(name.toLowerCase()) ?? 0) > 1;
          const pagePosition = 'linked student ' + (index + 1) + ' on this page';
          const label = !name ? pagePosition : needsOrdinal ? name + ', ' + pagePosition : displayName;
          return <li className={styles.item} key={studentId}>
            <a className="text-link" href={choice(studentId, query.childAfter)}>View result for {label}</a>
          </li>;
        })}</ul>
        {(query.childAfter || (children && children.length > CHILD_PAGE_SIZE && lastChild)) &&
          <nav className="pagination" aria-label="Linked child pages">
            {query.childAfter && <a className="button secondary" href={choice()}>First page</a>}
            {children && children.length > CHILD_PAGE_SIZE && lastChild && <a className="button secondary"
              href={choice(undefined, lastChild.studentId)}>Next page</a>}
          </nav>}
      </>}
    </section>
  </HomeworkFrame>;
}
