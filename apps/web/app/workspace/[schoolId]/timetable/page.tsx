import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicClasses, academicYears, ApiError } from '../../../../lib/api';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { assignedClasses, IncompleteAssignedClasses } from '../../../../lib/assigned-class-api';
import { ACADEMICS_MANAGE, ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { IncompletePrintableTimetable, printableTimetablePeriods, subjects, timetablePeriods, timetableTerms } from '../../../../lib/curriculum-api';
import { getTeacherSubstitutionCapabilities } from '../../../../lib/teacher-substitution-capability-api';
import { SUBSTITUTIONS_DRAFT, SUBSTITUTIONS_READ, teacherSubstitutionGrants } from '../../../../lib/teacher-substitution-capability-contracts';
import { staffSubstitutionPath } from '../../../../lib/staff-substitution-contracts';
import {schoolTimetablePath,timetableProposal} from '../../../../lib/timetable-preflight-contracts';
import { termWeekdays, WEEKDAYS } from '../../../../lib/curriculum-contracts';
import { key } from '../../../../lib/auth';
import { classAgendaPath } from '../../../../lib/class-agenda-contracts';
import { sealClassAgenda } from '../../../../lib/class-agenda-ticket';
import { canDiscoverLessonPlan, lessonPlanPath } from '../../../../lib/dated-lesson-plan-contracts';
import { sealLessonSelection } from '../../../../lib/dated-lesson-plan-ticket';
import { EduverseMark } from '../../../mark';
import { PeriodForm } from './form';

export const metadata: Metadata = { title: 'Weekly timetable', robots: { index: false, follow: false } };
type Query = { year?: string; class?: string; term?: string; view?: string; weekday?:string;startsAt?:string;endsAt?:string };

export default async function TimetablePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Query>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const query = await searchParams;
  const printing = query.view === 'print';
  if (query.view !== undefined && (!printing || !query.year || !query.class || !query.term ||
    Object.keys(query).some(name => !['view','year','class','term'].includes(name)))) notFound();
  if ([query.year, query.class, query.term].some((id) => id !== undefined && !schoolIdSchema.safeParse(id).success) ||
      (query.class && !query.year) || (query.term && !query.class)) notFound();
  const academicRead = school.permissions.includes(ACADEMICS_READ);
  const canManage = academicRead && school.permissions.includes(ACADEMICS_MANAGE);
  const years = academicRead ? await academicView(academicYears(token, school.id)) : [];
  const year = years.find(({ id }) => id === query.year);
  if (academicRead && query.year && !year) notFound();
  const schoolClasses = year ? await academicView(academicClasses(token, school.id, year.id)) : [];
  const classRecord = schoolClasses.find(({ id, yearId }) => id === query.class && yearId === query.year);
  const loadedAssignments = academicRead ? [] : await academicView(
    assignedClasses(token, school.id, { requireCompleteResponse: true }).catch((error: unknown) => {
      if (error instanceof IncompleteAssignedClasses) return null;
      throw error;
    }));
  const assignments = loadedAssignments ?? [];
  if (!academicRead && loadedAssignments !== null && !assignments.length) notFound();
  const assigned = assignments.find(({ yearId, classId }) => yearId === query.year && classId === query.class);
  // Only a fresh school-wide class list for a verified year can offer a
  // parent chooser. Assignment-only or denied selections cannot use it.
  const recoverClassChoice = !!(academicRead && year && query.class && !classRecord);
  if (loadedAssignments !== null && ((!academicRead && query.year && !assigned) ||
      (query.class && !classRecord && !assigned && !recoverClassChoice))) notFound();
  const group = year && classRecord ? { yearId: year.id, yearLabel: year.label, classId: classRecord.id, label: classRecord.label, section: classRecord.section } : assigned;
  const terms = group ? await academicView(timetableTerms(token, school.id, group.yearId, group.classId)) : [];
  const selectedTerm = terms.find(({ id }) => id === query.term);
  // The native term UUID is unique. Multiple representations cannot prove one
  // date window for printed periods or staff scheduling; do not choose the first.
  const ambiguousTerm = !!selectedTerm && terms.filter(({ id }) => id.toLowerCase() === selectedTerm.id.toLowerCase()).length > 1;
  const term = ambiguousTerm ? undefined : selectedTerm;
  if (loadedAssignments !== null && query.term && !selectedTerm && !recoverClassChoice) notFound();
  if (printing && loadedAssignments !== null && !ambiguousTerm) {
    if (!group || !term || recoverClassChoice) notFound();
    const periods = await academicView(printableTimetablePeriods(token, school.id, group.yearId, group.classId, term.id).catch((error: unknown) => {
      if (error instanceof IncompletePrintableTimetable ||
          (error instanceof ApiError && [502,503,504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }));
    const scope={year:group.yearId,class:group.classId,term:term.id};
    const back=schoolTimetablePath(school.id,scope);
    const {ClassTimetablePrintView}=await import('./print-view');
    return <ClassTimetablePrintView school={school.displayName} group={group} term={term} periods={periods}
      back={back} retry={back+'&view=print'} />;
  }
  // Assignment-only scope is not sufficient to open the staff class agenda.
  // Its destination rechecks the exact class and separate calendar/exam grants.
  const classAgenda = !ambiguousTerm && academicRead && year && classRecord
    ? classAgendaPath(school.id, await sealClassAgenda(key(), token, {
        school: school.id, year: year.id, cls: classRecord.id,
      }))
    : undefined;
  const readWeeklyPeriods = academicRead ? timetablePeriods : printableTimetablePeriods;
  const weeklyPeriods = group && term ? await academicView(
    readWeeklyPeriods(token, school.id, group.yearId, group.classId, term.id).catch((error: unknown) => {
      if (error instanceof IncompletePrintableTimetable ||
          (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }),
  ) : [];
  // Scheduling choices are relevant only after a complete timetable is verified.
  const yearSubjects = group && term && canManage && weeklyPeriods !== null ? await academicView(
    subjects(token, school.id, group.yearId).catch((error: unknown) => {
      if (error instanceof ApiError && error.status >= 500 && error.status < 600) return null;
      throw error;
    }),
  ) : [];
  const periods = weeklyPeriods ?? [];
  const canOpenSubstitutions = periods.length > 0 && [SUBSTITUTIONS_DRAFT, SUBSTITUTIONS_READ].some(grant => school.permissions.includes(grant)) &&
    await getTeacherSubstitutionCapabilities(token, school.id).then(caps => {
      const access=teacherSubstitutionGrants(school.permissions,caps);
      return access.canRead || access.canDraft;
    }).catch(() => false);
  const lessonPlanLinks = group && term && canDiscoverLessonPlan(school.permissions)
    ? new Map(await Promise.all(periods.map(async(row) => [row.id, lessonPlanPath(school.id,
        await sealLessonSelection(key(),token,{kind:'period',period:{
          school:school.id,year:group.yearId,cls:group.classId,term:term.id,period:row.id,
          startsOn:term.startsOn,endsOn:term.endsOn,weekday:row.weekday,
        }}))] as const))) : new Map<string,string>();
  const picked=timetableProposal.safeParse({weekday:query.weekday,startsAt:query.startsAt,endsAt:query.endsAt});
  const proposal=canManage&&term&&picked.success&&termWeekdays(term).some(day=>String(day.value)===picked.data.weekday)?picked.data:undefined;
  const workspace = '/workspace/' + school.id;
  const base = workspace + '/timetable';
  const selection = (year: string, cls?: string, term?: string) => base + '?' + new URLSearchParams({
    year, ...(cls ? { class: cls } : {}), ...(term ? { term } : {}),
  });
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={workspace}>{school.displayName}</Link>
        {query.year && <><span aria-hidden="true">/</span><Link href={base}>Timetable</Link></>}
        {academicRead && group && <><span aria-hidden="true">/</span><Link href={selection(group.yearId)}>{group.yearLabel}</Link></>}
      </nav>
      <p className="eyebrow">{group ? group.label + ' · Section ' + group.section : year?.label ?? school.displayName}</p><h1>Weekly timetable</h1>
      <p className="lead">Periods recur each week within the selected term. All times are in the school’s local time.</p>
      {loadedAssignments === null && <section className="panel" aria-labelledby="timetable-assignments-unverified">
        <h2 id="timetable-assignments-unverified">Class assignments could not be verified</h2>
        <p role="alert">No classes, terms or periods are shown until your assignments can be verified.</p>
        <a className="button secondary" href={query.year
          ? selection(query.year, query.class, query.term) + (printing ? '&view=print' : '') : base}>Retry this timetable</a>
      </section>}
      {loadedAssignments !== null && !query.year && <section className="panel" aria-label={academicRead ? 'Academic years' : 'Assigned classes'}>
        <h2>{academicRead ? 'Select an academic year' : 'Select an assigned class'}</h2>
        {academicRead ? years.length ? <ul className="academic-list">{years.map((row) => <li key={row.id}>
          <strong>{row.label}</strong><Link className="button secondary" href={selection(row.id)} aria-label={'Select year ' + row.label}>Select year</Link>
        </li>)}</ul> : <p className="hint">No academic years are available.</p> :
          <ul className="academic-list">{assignments.map((row) => <li key={row.classId}>
            <div><strong>{row.label} · {row.section}</strong><p className="hint">{row.yearLabel}</p></div>
            <Link className="button secondary" href={selection(row.yearId, row.classId)} aria-label={'Select class ' + row.label + ' section ' + row.section}>Select class</Link>
          </li>)}</ul>}
      </section>}
      {year && recoverClassChoice && <section className="panel" aria-labelledby="timetable-class-unavailable">
        <h2 id="timetable-class-unavailable">Selected class unavailable</h2>
        <p>This class is not listed for the selected academic year. No periods were loaded.</p>
        <a className="button secondary" href={selection(year.id)}>Choose a class for this year</a>
      </section>}
      {year && !group && !recoverClassChoice && <section className="panel" aria-label="Classes"><h2>Select a class</h2>
        {schoolClasses.length ? <ul className="academic-list">{schoolClasses.map((row) => <li key={row.id}>
          <strong>{row.label} · {row.section}</strong>
          <Link className="button secondary" href={selection(year.id, row.id)} aria-label={'Select class ' + row.label + ' section ' + row.section}>Select class</Link>
        </li>)}</ul> : <p className="hint">No classes are available in this academic year.</p>}
      </section>}
      {classAgenda && <p><a className="button secondary" href={classAgenda}>Check this class’s calendar and exams</a></p>}
      {group && selectedTerm && ambiguousTerm && <section className="panel" aria-labelledby="timetable-term-unverified">
        <h2 id="timetable-term-unverified">Selected timetable term could not be verified</h2>
        <p role="alert">No periods are shown until the selected term can be verified.</p>
        <a className="button secondary" href={selection(group.yearId, group.classId, selectedTerm.id) + (printing ? '&view=print' : '')}>
          Retry this exact timetable term</a>
      </section>}
      {group && !ambiguousTerm && <section className="panel" aria-label="Academic terms"><h2>Select a term</h2>
        {terms.length ? <ul className="academic-list">{terms.map((item) => <li key={item.id}>
          <div><strong>{item.label}</strong><p className="hint">{item.startsOn} to {item.endsOn}</p></div>
          {term?.id === item.id ? <span>Selected term</span> : <Link className="button secondary" href={selection(group.yearId, group.classId, item.id)}
            aria-label={'View timetable for ' + item.label}>View timetable</Link>}
        </li>)}</ul> : <>
          <p className="hint">No academic terms are available for this class.</p>
          {canManage && <p><a className="button secondary"
            href={workspace + '/curriculum?' + new URLSearchParams({ year: group.yearId })}>Open curriculum to add a term</a></p>}
        </>}
      </section>}
      {group && term && weeklyPeriods === null && <section className="panel" aria-labelledby="assigned-timetable-unavailable">
        <h2 id="assigned-timetable-unavailable">{academicRead ? 'Weekly timetable could not be verified' : 'Assigned weekly timetable could not be verified'}</h2>
        <p role="alert">No periods are shown until a complete weekly timetable can be verified.</p>
        <a className="button secondary" href={selection(group.yearId, group.classId, term.id)}>Retry this weekly timetable</a>
      </section>}
      {group && term && weeklyPeriods !== null && <div className="academic-layout attendance-roster">
        <section className="panel" aria-labelledby="weekly-periods"><h2 id="weekly-periods">Periods for {term.label}</h2>
          {periods.length > 0 && periods.length < 500 && <p><a className="button secondary"
            href={schoolTimetablePath(school.id,{year:group.yearId,class:group.classId,term:term.id})+'&view=print'}>Open print view</a></p>}
          {canManage&&<p><a className="button secondary" href={schoolTimetablePath(school.id,{year:group.yearId,class:group.classId,term:term.id},proposal,true)}>Check proposed class time</a></p>}
          {canManage&&<p><a className="button secondary" href={base+'/placement-preview?'+new URLSearchParams({year:group.yearId,class:group.classId,term:term.id})}>Check manual timetable placement</a></p>}
          {canManage&&<p><a className="button secondary" href={base+'/reviewed-placement?'+new URLSearchParams({year:group.yearId,class:group.classId,term:term.id})}>Review and schedule one period</a></p>}
          {!canManage && <p className="hint">Your account can view this timetable but cannot schedule periods.</p>}
          {periods.length ? <div className="table-scroll academic-table" tabIndex={0} role="region" aria-label="Weekly timetable periods">
            <table><thead><tr><th scope="col">Day</th><th scope="col">Local time</th><th scope="col">Subject</th><th scope="col">Room</th>{canOpenSubstitutions&&<th scope="col">Dated cover</th>}{lessonPlanLinks.size>0&&<th scope="col">Dated planning</th>}</tr></thead>
              <tbody>{periods.map((row) => <tr key={row.id}><td>{WEEKDAYS[row.weekday - 1]}</td>
                <td><time dateTime={row.startsAt}>{row.startsAt}</time> to <time dateTime={row.endsAt}>{row.endsAt}</time></td>
                <td>{row.subjectCode} · {row.subjectLabel}</td><td>{row.room ?? 'Not set'}</td>
                {canOpenSubstitutions&&<td><a href={staffSubstitutionPath(school.id,{year:group.yearId,cls:group.classId,term:term.id,period:row.id})}
                  aria-label={'Choose a cover date for '+row.subjectLabel+' at '+row.startsAt}>Choose cover date</a></td>}
                {lessonPlanLinks.has(row.id)&&<td><a href={lessonPlanLinks.get(row.id)}
                  aria-label={'Choose a lesson plan date for '+row.subjectLabel+' at '+row.startsAt}>Choose lesson date</a></td>}</tr>)}</tbody></table>
          </div> : <p className="hint">No weekly periods have been scheduled.</p>}
          {periods.length === 500 && <p className="hint">Showing the first 500 periods for this term.</p>}
        </section>
        {canManage && (yearSubjects === null ?
          <section className="panel"><h2>Schedule a period</h2>
            <p role="status">Scheduling unavailable: subject options could not be loaded. The timetable remains visible.</p></section> :
          yearSubjects.length ? <PeriodForm key={JSON.stringify([school.id, group.yearId, group.classId, term.id, proposal ?? null])} subjects={yearSubjects} weekdays={termWeekdays(term)} proposal={proposal}
          context={{ schoolId: school.id, yearId: group.yearId, classId: group.classId, termId: term.id }} /> :
          <section className="panel"><h2>No subjects to schedule</h2><p className="hint">Add a subject in <Link
            href={workspace + '/curriculum?' + new URLSearchParams({ year: group.yearId })}>Curriculum</Link> first.</p></section>)}
      </div>}
    </main>
  </div>;
}
