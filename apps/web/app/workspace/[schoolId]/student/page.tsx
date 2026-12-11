import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { HOMEWORK_PAGE } from '../../../../lib/homework-contracts';
import { studentAssignmentFingerprint } from '../../../../lib/student-feedback-api';
import { isOrderedOwnHomeworkPage, ownHomework, ownHomeworkAnswer, ownStudent } from '../../../../lib/student-homework-api';
import { ownHomeworkQuery } from '../../../../lib/student-homework-contracts';
import { learnerDayDate, learnerDayPagePath } from '../../../../lib/learner-day-timetable';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import styles from '../homework/homework.module.css';
import { StudentAnswerForm } from './form';

export const metadata: Metadata = { title: 'Student workspace', robots: { index: false, follow: false } };

export default async function StudentWorkspace({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string | string[]; work?: string | string[] }>;
}) {
  const query = ownHomeworkQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { after, work } = query.data;
  const { school, token } = await signedSchool((await params).schoolId);
  const base = '/workspace/' + school.id + '/student';
  const student = await academicView(ownStudent(token, school.id)).catch((error: unknown) => {
    if ((error instanceof ApiError && error.status >= 500 && error.status < 600) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
  if (!student) {
    const retryQuery = new URLSearchParams({ ...(after ? { after } : {}), ...(work ? { work } : {}) });
    const retryUrl = base + (retryQuery.size ? '?' + retryQuery : '');
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Student workspace">
      <section className={'panel ' + styles.panel} aria-labelledby="student-access-unavailable">
        <h2 id="student-access-unavailable">Student access temporarily unavailable</h2>
        <p id="student-access-unavailable-detail" role="status">We couldn’t check your student access in this school. No assignments are shown.</p>
        <p><a className="button secondary" href={retryUrl} aria-describedby="student-access-unavailable-detail">Check student access again</a></p>
      </section>
    </HomeworkFrame>;
  }
  const returnUrl = after ? base + '?' + new URLSearchParams({ after }) : base;
  const open = (id: string) => base + '?' + new URLSearchParams({ ...(after ? { after } : {}), work: id }) + '#written-answer';
  const records = await academicView(ownHomework(token, school.id, after)).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 502) return null;
    throw error;
  });
  if (!records || !isOrderedOwnHomeworkPage(records, after)) {
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Student workspace">
      <section className={'panel ' + styles.panel} aria-labelledby="homework-status-unavailable">
        <h2 id="homework-status-unavailable">Homework status unavailable</h2>
        <p role="status">We couldn’t verify this page of assignments. No submission status is shown.</p>
        <p><a className="button secondary" href={work ? open(work) : returnUrl}>Reload this assignment page</a></p>
      </section>
    </HomeworkFrame>;
  }
  const visible = records.slice(0, HOMEWORK_PAGE);
  const last = visible.at(-1);
  const selected = work ? visible.find((row) => row.id === work) : undefined;
  if (work && !selected) notFound();
  // Presentation order applies only after slicing the verified keyset page.
  // Continue paging from the last raw row, never from the reordered list.
  const displayed = selected ? [] : visible.toSorted((a, b) =>
    Number(a.submissionRevision !== null) - Number(b.submissionRevision !== null) || a.dueOn.localeCompare(b.dueOn));
  const saved = selected?.submissionRevision != null
    ? await academicView(ownHomeworkAnswer(token, school.id, selected.id)).catch((error: unknown) => {
      if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    })
    : undefined;
  const answerChanged = saved != null && saved.revision !== selected?.submissionRevision;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Student workspace">
    <p className="lead">Signed in as {student.displayName}. Only published work for your classes appears here.</p>
    {selected && <section className={'panel ' + styles.panel} aria-labelledby="assignment-answer">
      <Link className="text-link" href={returnUrl} prefetch={false}>Back to assignments</Link>
      <h2 id="assignment-answer">{selected.title}</h2>
      <p>Due <time dateTime={selected.dueOn}>{selected.dueOn}</time> (school local date)</p>
      <p className={styles.instructions}>{selected.instructions}</p>
      {saved === null || answerChanged ? <section aria-labelledby="written-answer">
        <h2 id="written-answer">Your written answer</h2>
        <p role="status">{answerChanged
          ? 'Your saved answer changed while this assignment was loading. Reload the latest answer before editing.'
          : 'We couldn’t check your saved answer. Editing is unavailable until it can be loaded.'}</p>
        <p><a className="button secondary" href={open(selected.id)}>Reload latest answer</a></p>
      </section> : <StudentAnswerForm key={selected.id} schoolId={school.id} workId={selected.id} initial={saved} feedbackBase={base}
        assignmentFingerprint={studentAssignmentFingerprint(selected)} after={after} />}
    </section>}
    {!selected && <p><a className="button secondary" href={learnerDayPagePath(school.id)}>Check regular periods for a date</a></p>}
    {!selected && <section className={'panel ' + styles.panel} aria-labelledby="student-homework-label">
      <h2 id="student-homework-label">Published assignments</h2>
      {displayed.length ? <>
        <p className="hint">On this page, assignments without a submission appear first, then by school-local due date.</p>
        <ul className={styles.items}>{displayed.map((row) => <li key={row.id} className={styles.item}>
        <h3>{row.title}</h3>
        <p className="hint">{row.classLabel} · Section {row.section} · {row.subjectLabel}</p>
        <p>Due <time dateTime={row.dueOn}>{row.dueOn}</time> (school local date)</p>
        <p className={styles.status}>{row.submissionRevision === null ? 'Not submitted' : 'Submitted'}</p>
        <div><Link className="button secondary" prefetch={false} aria-label={'Open ' + row.title} href={open(row.id)}>Open assignment</Link></div>
        {learnerDayDate(row.dueOn) && <p><a className="text-link" href={learnerDayPagePath(school.id, row.dueOn)}>
          Check regular periods on {row.dueOn}
        </a></p>}
        </li>)}</ul>
      </> : <p className="hint">No published homework is available for your classes on this page.</p>}
      <HomeworkPager first={after && base} next={records.length > HOMEWORK_PAGE && last ?
        base + '?' + new URLSearchParams({ after: last.id }) : undefined} />
    </section>}
  </HomeworkFrame>;
}
