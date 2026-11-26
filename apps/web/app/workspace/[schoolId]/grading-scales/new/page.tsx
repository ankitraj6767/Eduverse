import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { gradingScale, gradingScales } from '../../../../../lib/grading-scale-api';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../exams/exam.module.css';
import { scaleManager } from '../access';
import { ScaleForm } from './form';

export const metadata: Metadata = { title: 'Create a grading scale version', robots: { index: false, follow: false } };
export default async function NewGradingScale({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ base?: string | string[] }>;
}) {
  const { school, token } = await scaleManager((await params).schoolId);
  const id = schoolIdSchema.optional().safeParse((await searchParams).base);
  if (!id.success) notFound();
  const existing = id.data ? await academicView(gradingScale(token, school.id, id.data)) : null;
  if (!existing) await academicView(gradingScales(token, school.id));
  const root = '/workspace/' + school.id + '/grading-scales';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName}
    title={existing ? 'Create the next scale version' : 'Create a grading scale'}>
    <p><Link className="button secondary" href={root}>Back to latest grading scales</Link></p>
    <section className={'panel ' + styles.panel}><h2>{existing ? existing.label + ' · Version ' + existing.version : 'Define the scale'}</h2>
      <p className="hint">Review each minimum percentage and grade label before saving. You need one band at 0%. Saving never changes an earlier version.</p>
      {existing?.version === Number.MAX_SAFE_INTEGER ? <p>This scale key reached its version limit.</p> :
        <ScaleForm key={existing?.id ?? 'new'} schoolId={school.id} existing={existing} root={root} />}
    </section>
  </HomeworkFrame>;
}
