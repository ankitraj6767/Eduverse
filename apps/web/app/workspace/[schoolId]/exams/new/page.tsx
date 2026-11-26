import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicClasses, academicYears } from '../../../../../lib/api';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../../lib/contracts';
import { subjects, terms } from '../../../../../lib/curriculum-api';
import { verifyExamCalendar } from '../../../../../lib/exam-api';
import { EXAMS_MANAGE } from '../../../../../lib/exam-contracts';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../exam.module.css';
import { NewExamForm } from './form';

export const metadata: Metadata = { title: 'Schedule an exam', robots: { index: false, follow: false } };

export default async function ScheduleExamPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ year?: string | string[] }>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (![EXAMS_MANAGE, ACADEMICS_READ].every((key) => school.permissions.includes(key))) notFound();
  const { year: rawYear } = await searchParams;
  if (rawYear !== undefined && !schoolIdSchema.safeParse(rawYear).success) notFound();
  await academicView(verifyExamCalendar(token, school.id));
  const years = await academicView(academicYears(token, school.id));
  const year = years.find(({ id }) => id === rawYear);
  if (rawYear && !year) notFound();
  const [classOptions, termOptions, subjectOptions] = year ? await academicView(Promise.all([
    academicClasses(token, school.id, year.id), terms(token, school.id, year.id), subjects(token, school.id, year.id),
  ])) : [[], [], []];
  const base = '/workspace/' + school.id + '/exams';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="Schedule an exam">
    <p className="lead">Save a draft first. Enter the date and times in the school’s local time. You can publish separately from the calendar.</p>
    <p><Link className="button secondary" href={base}>Back to school exam calendar</Link></p>
    {!year ? <section className="panel">
      <h2>Select an academic year</h2>
      {years.length ? <ul className="academic-list">{years.map((option) => <li key={option.id}>
        <strong>{option.label}</strong><Link className="button secondary" href={base + '/new?' + new URLSearchParams({ year: option.id })}
          aria-label={'Select exam year ' + option.label}>Select year</Link></li>)}</ul> : <p className="hint">No academic years are available.</p>}
    </section> : <section className={'panel ' + styles.panel} aria-labelledby="selected-exam-year">
      <h2 id="selected-exam-year">{year.label}</h2>
      <p><Link className="text-link" href={base + '/new'}>Choose another year</Link></p>
      {!classOptions.length || !termOptions.length || !subjectOptions.length ?
        <p className="hint">This year needs at least one class, term and subject before an exam can be scheduled.</p> :
        <NewExamForm key={year.id} schoolId={school.id} yearId={year.id} classes={classOptions} terms={termOptions} subjects={subjectOptions} />}
    </section>}
  </HomeworkFrame>;
}
