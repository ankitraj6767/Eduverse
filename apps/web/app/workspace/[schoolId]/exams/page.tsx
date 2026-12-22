import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { z } from 'zod';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ACADEMICS_READ } from '../../../../lib/contracts';
import { staffExams } from '../../../../lib/exam-api';
import { examDateOrder, EXAM_PAGE_SIZE, EXAMS_MANAGE, EXAMS_READ } from '../../../../lib/exam-contracts';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import styles from './exam.module.css';
import { ExamStateForm } from './state-form';

export const metadata: Metadata = { title: 'School exam calendar', robots: { index: false, follow: false } };
const querySchema = z.object({ after: z.uuid().optional() });
const statuses = { DRAFT: 'Draft', PUBLISHED: 'Published', CANCELLED: 'Cancelled' };

export default async function ExamStaffPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const permissions = school.permissions;
  if (![EXAMS_READ, EXAMS_MANAGE].some((permission) => permissions.includes(permission))) notFound();
  const query = querySchema.safeParse(await searchParams);
  if (!query.success) notFound();
  const { after } = query.data;
  const records = await academicView(staffExams(token, school.id, after));
  const pageRows = records.slice(0, EXAM_PAGE_SIZE);
  const last = pageRows.at(-1);
  const mayManage = permissions.includes(EXAMS_MANAGE);
  const mayCreate = mayManage && permissions.includes(ACADEMICS_READ);
  const base = '/workspace/' + school.id + '/exams';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="School exam calendar">
    <p className="lead">Staff schedule. All dates and times use the school’s local time. Publishing makes a schedule visible to linked students and families without sending notices.</p>
    {mayCreate ? <Link className="button" href={base + '/new'}>Schedule an exam</Link> :
      <p className="hint">{mayManage ? 'Academic catalog access is required to schedule exams. You can still change existing exam states.' :
        'Your account can view this calendar but cannot make changes.'}</p>}
    <section className={'panel ' + styles.panel} aria-labelledby="exam-sessions">
      <h2 id="exam-sessions">Exam sessions</h2>
      {pageRows.length ? <ul className={styles.list}>
        {[...pageRows].sort(examDateOrder).map((row) => <li key={row.id} className={styles.card}>
          <p className="eyebrow">{statuses[row.state]}</p><h3>{row.title}</h3>
          <dl><dt>Class</dt><dd>{row.classLabel} · Section {row.section}</dd>
            <dt>Subject</dt><dd>{row.subjectLabel}</dd>
            <dt>Date</dt><dd><time dateTime={row.examOn}>{row.examOn}</time></dd>
            <dt>Local time</dt><dd><time dateTime={row.startsAt}>{row.startsAt}</time> to <time dateTime={row.endsAt}>{row.endsAt}</time></dd>
            <dt>Room</dt><dd>{row.room ?? 'Not set'}</dd></dl>
          {mayManage && ((row.state==='DRAFT' && row.revision===0)||(row.state==='CANCELLED' && row.revision===1)) && process.env.EDUVERSE_REVIEWED_EXAM_DRAFT_REPLACEMENT_ENABLED==='true' &&
            <Link className="button secondary" href={base+'/'+row.id+'/replace'}>{row.state==='DRAFT'?'Review draft replacement':'Check recorded draft replacement'}</Link>}
          {mayManage && <ExamStateForm schoolId={school.id} row={{ id: row.id, title: row.title, state: row.state, revision: row.revision }} />}
        </li>)}
      </ul> : <p className="hint">No exam sessions are available on this page.</p>}
      <HomeworkPager first={after && base} next={records.length > EXAM_PAGE_SIZE && last ?
        base + '?' + new URLSearchParams({ after: last.id }) : undefined} />
    </section>
  </HomeworkFrame>;
}
