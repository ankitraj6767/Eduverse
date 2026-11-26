import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../lib/contracts';
import { gradingScales } from '../../../../lib/grading-scale-api';
import { SCALE_PAGE } from '../../../../lib/grading-scale-contracts';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import styles from '../exams/exam.module.css';
import { scaleManager } from './access';

export const metadata: Metadata = { title: 'Exam grading scales', robots: { index: false, follow: false } };
export default async function GradingScaleList({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string | string[] }>;
}) {
  const { school, token } = await scaleManager((await params).schoolId);
  const { after } = await searchParams;
  const cursor = schoolIdSchema.optional().safeParse(after);
  if (!cursor.success) notFound();
  const records = await academicView(gradingScales(token, school.id, cursor.data));
  const rows = records.slice(0, SCALE_PAGE);
  const last = rows.at(-1);
  const base = '/workspace/' + school.id + '/grading-scales';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="Exam grading scales">
    <p className="lead">A grading scale version is permanent. Creating a later version does not change marks or exams already bound to an older one.</p>
    <Link className="button" href={base + '/new'}>Create a grading scale</Link>
    <section className={'panel ' + styles.panel}><h2>Latest version for each scale</h2>
      {rows.length ? <ul className="academic-list">{rows.map((row) => <li key={row.id}>
        <div><strong>{row.label}</strong><p className="hint">{row.key} · Version {row.version}</p></div>
        <div className={styles.actions}><Link className="button secondary" href={base + '/' + row.id} prefetch={false}
          aria-label={'Preview ' + row.label + ' version ' + row.version}>Preview exact version</Link>
          {row.version < Number.MAX_SAFE_INTEGER && <Link className="button secondary" href={base + '/new?' + new URLSearchParams({ base: row.id })}
            aria-label={'Create next version of ' + row.label} prefetch={false}>Create next version</Link>}</div>
      </li>)}</ul> : <p className="hint">No grading scales are available on this page.</p>}
      <HomeworkPager first={cursor.data && base} next={records.length > SCALE_PAGE && last ? base + '?' + new URLSearchParams({ after: last.id }) : undefined} />
    </section>
  </HomeworkFrame>;
}
