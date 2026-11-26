import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { HOMEWORK_PAGE } from '../../../../lib/homework-contracts';
import { studentAssignmentFingerprint } from '../../../../lib/student-feedback-api';
import { ownHomework, ownHomeworkAnswer, ownStudent } from '../../../../lib/student-homework-api';
import { ownHomeworkQuery } from '../../../../lib/student-homework-contracts';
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
  const student = await academicView(ownStudent(token, school.id));
  const records = await academicView(ownHomework(token, school.id, after));
  const visible = records.slice(0, HOMEWORK_PAGE);
  const last = visible.at(-1);
  const selected = work ? visible.find((row) => row.id === work) : undefined;
  if (work && !selected) notFound();
  const saved = selected?.submissionRevision != null ? await academicView(ownHomeworkAnswer(token, school.id, selected.id)) : undefined;
  const base = '/workspace/' + school.id + '/student';
  const returnUrl = after ? base + '?' + new URLSearchParams({ after }) : base;
  const open = (id: string) => base + '?' + new URLSearchParams({ ...(after ? { after } : {}), work: id }) + '#written-answer';

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="Student workspace">
    <p className="lead">Signed in as {student.displayName}. Only published work for your classes appears here.</p>
    {selected && <section className={'panel ' + styles.panel} aria-labelledby="assignment-answer">
      <Link className="text-link" href={returnUrl} prefetch={false}>Back to assignments</Link>
      <h2 id="assignment-answer">{selected.title}</h2>
      <p>Due <time dateTime={selected.dueOn}>{selected.dueOn}</time> (school local date)</p>
      <p className={styles.instructions}>{selected.instructions}</p>
      <StudentAnswerForm key={selected.id} schoolId={school.id} workId={selected.id} initial={saved} feedbackBase={base}
        assignmentFingerprint={studentAssignmentFingerprint(selected)} after={after} />
    </section>}
    {!selected && <section className={'panel ' + styles.panel} aria-labelledby="student-homework-label">
      <h2 id="student-homework-label">Published assignments</h2>
      {visible.length ? <ul className={styles.items}>{visible.map((row) => <li key={row.id} className={styles.item}>
        <h3>{row.title}</h3>
        <p className="hint">{row.classLabel} · Section {row.section} · {row.subjectLabel}</p>
        <p>Due <time dateTime={row.dueOn}>{row.dueOn}</time> (school local date)</p>
        <p className={styles.status}>{row.submissionRevision === null ? 'Not submitted' : 'Submitted'}</p>
        <div><Link className="button secondary" prefetch={false} aria-label={'Open ' + row.title} href={open(row.id)}>Open assignment</Link></div>
      </li>)}</ul> : <p className="hint">No published homework is available for your classes on this page.</p>}
      <HomeworkPager first={after && base} next={records.length > HOMEWORK_PAGE && last ?
        base + '?' + new URLSearchParams({ after: last.id }) : undefined} />
    </section>}
  </HomeworkFrame>;
}
