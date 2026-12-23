import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicYears } from '../../../../lib/api';
import { ACADEMICS_MANAGE, ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { subjects, terms } from '../../../../lib/curriculum-api';
import { EduverseMark } from '../../../mark';
import { canReadSubjectGroups, subjectGroupPath } from '../../../../lib/subject-group-contracts';
import { CurriculumForm } from './form';
import { canReadTermCalendar, termCalendarPath, termCalendarWindow } from '../../../../lib/term-calendar-contracts';
import { yearAgendaPath } from '../../../../lib/year-agenda-contracts';

export const metadata: Metadata = { title: 'Curriculum', robots: { index: false, follow: false } };
export default async function Curriculum({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ year?: string }>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (!school.permissions.includes(ACADEMICS_READ)) notFound();
  const { year: yearQuery } = await searchParams;
  if (yearQuery !== undefined && !schoolIdSchema.safeParse(yearQuery).success) notFound();
  const years = await academicView(academicYears(token, school.id));
  const year = years.find((record) => record.id === yearQuery);
  if (yearQuery && !year) notFound();
  const [yearTerms, yearSubjects] = year ? await academicView(Promise.all([
    terms(token, school.id, year.id), subjects(token, school.id, year.id),
  ])) : [[], []];
  const canCreate = school.permissions.includes(ACADEMICS_MANAGE);
  const canOpenCalendar = canReadTermCalendar(school.permissions);
  const canOpenSubjectGroups = year && canReadSubjectGroups(school.permissions);
  const base = '/workspace/' + school.id;
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={base}>{school.displayName}</Link>
        {year && <><span aria-hidden="true">/</span><Link href={base + '/curriculum'}>Curriculum</Link></>}
      </nav>
      <p className="eyebrow">{year?.label ?? school.displayName}</p><h1>{year ? 'Terms and subjects' : 'Curriculum'}</h1>
      {!year ? <section className="panel" aria-label="Academic years">
        <h2>Select an academic year</h2>
        {years.length ? <ul className="academic-list">{years.map((row) => <li key={row.id}><strong>{row.label}</strong>
          <Link className="button secondary" href={base + '/curriculum?' + new URLSearchParams({ year: row.id })}
            aria-label={'View curriculum for ' + row.label}>View curriculum</Link>
          {canOpenCalendar&&<Link className="button secondary" prefetch={false} href={yearAgendaPath(school.id,row.id)}
            aria-label={'Academic-year agenda for ' + row.label}>Academic-year agenda</Link>}</li>)}</ul> :
          <p className="hint">No academic years are available. Start in <Link href={base + '/academics'}>Academic setup</Link>.</p>}
      </section> : <>
        <p className="lead">This academic year runs from <time dateTime={year.startsOn}>{year.startsOn}</time> to <time dateTime={year.endsOn}>{year.endsOn}</time>.</p>
        <div className="academic-layout">
          <section className="panel" aria-labelledby="term-list"><h2 id="term-list">Academic terms</h2>
            {yearTerms.length ? <ul className="academic-list">{yearTerms.map((term) => <li key={term.id}><div><strong>{term.label}</strong>
              <p className="hint"><time dateTime={term.startsOn}>{term.startsOn}</time> to <time dateTime={term.endsOn}>{term.endsOn}</time></p></div>
              {canOpenCalendar && termCalendarWindow(year, term, 0) && <Link className="button secondary" prefetch={false}
                href={termCalendarPath(school.id, year.id, term.id)} aria-label={'Calendar for ' + term.label}>Term calendar</Link>}
            </li>)}</ul> : <p className="hint">No terms have been added.</p>}
          </section>
          {canCreate && <p><a className="button secondary" href={base+'/curriculum/'+year.id+'/reviewed-term'}>Review a new term for this academic year</a></p>}
          {canCreate && <CurriculumForm key={year.id + ':term'} kind="term" schoolId={school.id} year={year} />}
        </div>
        {canOpenSubjectGroups && <p><a className="button secondary" href={subjectGroupPath(school.id,year.id)}>Subject groups for this academic year</a></p>}
        <div className="academic-layout attendance-roster">
          <section className="panel" aria-labelledby="subject-list"><h2 id="subject-list">Subjects</h2>
            {yearSubjects.length ? <ul className="academic-list">{yearSubjects.map((subject) => <li key={subject.id}><strong>{subject.label}</strong>
              <span>{subject.code}</span></li>)}</ul> : <p className="hint">No subjects have been added.</p>}
          </section>
          {canCreate && <p><a className="button secondary" href={base+'/curriculum/'+year.id+'/reviewed-subject'}>Review a new subject for this academic year</a></p>}
          {canCreate && <CurriculumForm key={year.id + ':subject'} kind="subject" schoolId={school.id} year={year} />}
        </div>
      </>}
    </main>
  </div>;
}
