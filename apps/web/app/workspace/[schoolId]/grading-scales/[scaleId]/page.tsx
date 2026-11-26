import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { gradingScale } from '../../../../../lib/grading-scale-api';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../exams/exam.module.css';
import { scaleManager } from '../access';
import { GradeBands } from '../bands';

export const metadata: Metadata = { title: 'Exact grading scale version', robots: { index: false, follow: false } };
export default async function GradingScaleDetail({ params }: { params: Promise<{ schoolId: string; scaleId: string }> }) {
  const { schoolId, scaleId } = await params;
  const { school, token } = await scaleManager(schoolId);
  const id = schoolIdSchema.safeParse(scaleId);
  if (!id.success) notFound();
  const record = await academicView(gradingScale(token, school.id, id.data));
  const base = '/workspace/' + school.id + '/grading-scales';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={record.label} caption={'Grading scale · Version ' + record.version}>
    <p><Link className="button secondary" href={base}>View latest grading scales</Link></p>
    <section className={'panel ' + styles.panel}><h2>Exact bands for version {record.version}</h2>
      <p className="hint">Scale key: {record.key}. This immutable version stays in place even if a later one is created.</p>
      <GradeBands bands={record.bands} />
    </section>
  </HomeworkFrame>;
}
