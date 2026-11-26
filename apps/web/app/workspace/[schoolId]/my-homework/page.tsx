import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../lib/contracts';
import { familyHomework } from '../../../../lib/homework-api';
import { HOMEWORK_PAGE } from '../../../../lib/homework-contracts';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import styles from '../homework/homework.module.css';

export const metadata: Metadata = { title: 'My homework', robots: { index: false, follow: false } };

export default async function FamilyHomeworkPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string }>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const { after } = await searchParams;
  if (after !== undefined && !schoolIdSchema.safeParse(after).success) notFound();
  const records = await academicView(familyHomework(token, school.id, after));
  const visible = records.slice(0, HOMEWORK_PAGE);
  const last = visible.at(-1);
  const base = '/workspace/' + school.id + '/my-homework';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Family portal" title="My homework">
    <p className="lead">Published homework for linked classes. Work cannot be submitted here.</p>
    <section className={'panel ' + styles.panel} aria-labelledby="linked-homework">
      <h2 id="linked-homework">Published assignments</h2>
      {visible.length ? <ul className={styles.items}>{visible.map((row) => <li key={row.id} className={styles.item}>
        <h3>{row.title}</h3><p className="hint">{row.classLabel} · Section {row.section} · {row.subjectLabel}</p>
        <p>Due <time dateTime={row.dueOn}>{row.dueOn}</time></p>
        <p className={styles.instructions}>{row.instructions}</p>
      </li>)}</ul> : <p className="hint">No published homework is available for your linked classes on this page.</p>}
      <HomeworkPager first={after && base} next={records.length > HOMEWORK_PAGE && last ?
        base + '?' + new URLSearchParams({ after: last.id }) : undefined} />
    </section>
  </HomeworkFrame>;
}
