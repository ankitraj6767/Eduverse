import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { academicClasses, academicYears, ApiError, classRoster, DIRECTORY_LIMIT, memberships, students } from '../../../../lib/api';
import { key, sessionToken } from '../../../../lib/auth';
import { admissionPlacementReturnPath, academicPlacementToken, canOpenAcademicPlacement, openAcademicPlacement, sealAcademicPlacement } from '../../../../lib/academic-placement-entry';
import { exactYearPlacement } from '../../../../lib/academic-placement-api';
import { canContinueRecordedPlacementToGuardian, recordedPlacementGuardianPath, sealRecordedPlacementGuardianEntry } from '../../../../lib/admission-guardian-handoff';
import { canPreviewPlacementReport, placementReportUrl, sealPlacementReport } from '../../../../lib/placement-report-preview';
import { studentRecord } from '../../../../lib/student-record-api';
import { classAgendaPath } from '../../../../lib/class-agenda-contracts';
import { canInspectClassStaff, classStaffPath } from '../../../../lib/class-staff-inspection-contracts';
import { sealClassAgenda } from '../../../../lib/class-agenda-ticket';
import { sealAttendancePlacementReturn } from '../../../../lib/attendance-placement-return';
import { canAccessAttendance } from '../../../../lib/attendance-contracts';
import { canReadPlacementProvenance, placementProvenancePath } from '../../../../lib/placement-provenance-contracts';
import { sealPlacementProvenance } from '../../../../lib/placement-provenance-ticket';
import { canReadPlacementTransitionContext, placementTransitionPath } from '../../../../lib/placement-transition-context';
import { sealPlacementTransition } from '../../../../lib/placement-transition-context-ticket';
import { ACADEMICS_MANAGE, ACADEMICS_READ, cursorSchema, schoolIdSchema } from '../../../../lib/contracts';
import { EduverseMark } from '../../../mark';
import { academicTerminologyLabels } from '../../../../lib/staff-terminology-api';
import { DEFAULT_STAFF_TERMINOLOGY } from '../../../../lib/staff-terminology-contracts';
import { AcademicForm } from './form';

export const metadata: Metadata = { title: 'Academic setup', robots: { index: false, follow: false }, referrer: 'no-referrer' };

async function authorized<T>(request: Promise<T>) {
  try {
    return await request;
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
    throw error;
  }
}

const dateFormat = new Intl.DateTimeFormat('en', { dateStyle: 'medium', timeZone: 'UTC' });
function academicDate(value: string) {
  return <time dateTime={value}>{dateFormat.format(new Date(value + 'T00:00:00Z'))}</time>;
}

export default async function AcademicSetup({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<{ year?: string; class?: string; after?: string; studentAfter?: string; placement?: string }>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const query = await searchParams;
  const after = cursorSchema.safeParse(query.after ?? '');
  const studentAfter = cursorSchema.safeParse(query.studentAfter ?? '');
  const selection = academicPlacementToken.optional().safeParse(query.placement);
  if (!id.success || (query.year !== undefined && !schoolIdSchema.safeParse(query.year).success) ||
      (query.class !== undefined && (!query.year || !schoolIdSchema.safeParse(query.class).success)) ||
      !after.success || !studentAfter.success || !selection.success || (selection.data && query.studentAfter !== undefined) ||
      ((query.after || query.studentAfter) && !query.class)) notFound();

  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const school = (await authorized(memberships(token))).find((item) => item.id === id.data);
  if (!school) notFound();
  const canRead = school.permissions.includes(ACADEMICS_READ);
  const canManage = school.permissions.includes(ACADEMICS_MANAGE);
  const canSeeStudents = school.permissions.includes('students.read');
  if ((!canRead && !canManage) || (!canRead && query.year)) notFound();

  const placement = selection.data;
  if (placement && !canOpenAcademicPlacement(school.permissions)) notFound();
  const placementEntry = placement ? await openAcademicPlacement(key(), placement, token, school.id) : null;
  if (placement && (!placementEntry || placementEntry.target)) notFound();
  const placementStudent = placementEntry ? await authorized(studentRecord(token, school.id, placementEntry.student)) : null;
  const admissionReturn = placementStudent && placementEntry?.admissionReturn && school.permissions.includes('admissions.read')
    ? admissionPlacementReturnPath(school.id, placementEntry.admissionReturn) : null;
  const years = canRead ? await authorized(academicYears(token, school.id)) : [];
  const year = years.find(({ id: yearId }) => yearId === query.year);
  if (query.year && !year) notFound();
  const returnedClasses = year ? await authorized(academicClasses(token, school.id, year.id)) : [];
  const classList = placementStudent ? returnedClasses.filter((row) => row.yearId === year?.id) : returnedClasses;
  const selectedClass = classList.find(({ id: classId }) => classId === query.class);
  if (query.class && !selectedClass) notFound();
  const placementState = placementStudent && year
    ? await authorized(exactYearPlacement(token, school.id, placementStudent.id, year.id)).catch((error: unknown) => {
      // The early year shortcut is optional; never infer an empty placement from an outage.
      const timeout = error instanceof DOMException && error.name === 'TimeoutError';
      if (!selectedClass && ((error instanceof ApiError && error.status >= 500 && error.status <= 599) || timeout))
        return { kind: 'unverified' as const };
      // Only the exact admission return can keep this classroom continuation.
      if (selectedClass && admissionReturn && ((error instanceof ApiError && [502, 503, 504].includes(error.status)) || timeout))
        return { kind: 'temporarily-unavailable' as const };
      throw error;
    }) : null;
  // A partial or otherwise unconfirmed placement cannot open an admission handoff's next step.
  const placementTemporarilyUnavailable = placementState?.kind === 'temporarily-unavailable' ||
    Boolean(admissionReturn && selectedClass && placementState?.kind === 'unverified');
  // Keep the exact admission year selected, but do not route to a class until the placement is known.
  const admissionYearNeedsRecheck = !!(admissionReturn && year && !selectedClass && placementState?.kind === 'unverified');
  const currentClass = placementState?.kind === 'placed' ? placementState.placement : null;
  const currentClassChoice = currentClass && classList.find(({id}) => id === currentClass.classId);
  const viewingDifferentClass = currentClass && selectedClass && selectedClass.id !== currentClass.classId;
  const guardianFromPlacement = placementEntry?.admissionReturn && placementStudent && year && selectedClass &&
      currentClass?.classId === selectedClass.id && canContinueRecordedPlacementToGuardian(school.permissions)
    ? recordedPlacementGuardianPath(school.id, placementEntry.admissionReturn.caseId,
      await sealRecordedPlacementGuardianEntry(key(),token,{
        school:school.id,student:placementStudent.id,year:year.id,classId:selectedClass.id,source:placementEntry.admissionReturn,
      })) : null;
  const [roster, candidates] = year && selectedClass && canSeeStudents && !placementTemporarilyUnavailable
    ? await Promise.all([
      authorized(classRoster(token, school.id, year.id, selectedClass.id, after.data)).catch((error: unknown) => {
        const temporary = (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError');
        // Only this exact admission's initial placement retains a classroom
        // after a roster outage; the placement proof itself is not missing.
        if (admissionReturn && placementState?.kind === 'empty' && temporary) return null;
        throw error;
      }),
      canManage ? placementStudent ? [placementStudent] : authorized(students(token, school.id, studentAfter.data)) : [],
    ])
    : [[], []];
  const initialRosterUnavailable = roster === null;
  const placementReview = !initialRosterUnavailable && placementStudent && year && selectedClass && placementState?.kind === 'empty'
    ? await sealAcademicPlacement(key(), token, school.id, placementStudent.id, {year:year.id,classId:selectedClass.id}) : undefined;

  const displayedRoster = roster?.slice(0,DIRECTORY_LIMIT) ?? [];
  const placementProvenanceLinks = year && selectedClass && canReadPlacementProvenance(school.permissions)
    ? new Map(await Promise.all(displayedRoster.map(async(row)=>[row.id,placementProvenancePath(school.id,
      await sealPlacementProvenance(key(),token,{school:school.id,year:year.id,cls:selectedClass.id,student:row.id},
        admissionReturn && currentClass?.classId === selectedClass.id && placementEntry?.student === row.id
          ? placementEntry.admissionReturn : undefined, after.data || undefined))] as const)))
    : new Map<string,string>();

  const placementTransitionLinks = year && selectedClass && canReadPlacementTransitionContext(school.permissions)
    ? new Map(await Promise.all(displayedRoster.map(async(row)=>[row.id,placementTransitionPath(school.id,
      await sealPlacementTransition(key(),token,{school:school.id,year:year.id,cls:selectedClass.id,student:row.id},
        after.data||undefined))] as const)))
    : new Map<string,string>();

  const exactAgendaLink = async (yearId: string, classId: string) => classAgendaPath(school.id,
    await sealClassAgenda(key(),token,{school:school.id,year:yearId,cls:classId}));
  const visibleYear = year?.id;
  const classAgendaLinks = canRead && visibleYear && !selectedClass && !admissionYearNeedsRecheck
    ? new Map(await Promise.all(classList.map(async(row)=>[row.id,await exactAgendaLink(visibleYear,row.id)] as const)))
    : new Map<string,string>();
  const selectedAgendaLink = canRead && visibleYear && selectedClass && !placementTemporarilyUnavailable && !initialRosterUnavailable
    ? await exactAgendaLink(visibleYear,selectedClass.id) : null;

  const display = canRead && !placementTemporarilyUnavailable && !initialRosterUnavailable ? await academicTerminologyLabels(token, school.id, school.permissions) : DEFAULT_STAFF_TERMINOLOGY;
  const base = '/workspace/' + school.id + '/academics';
  const url = (values: Record<string, string>) => base + '?' + new URLSearchParams({ ...values, ...(placement ? { placement } : {}) });
  const yearQuery = year ? { year: year.id } : null;
  const classQuery = year && selectedClass ? { year: year.id, class: selectedClass.id } : null;
  // The roster and the ordinary placement options advance independently.
  const pagedClassUrl = (scope: { year: string; class: string }, rosterAfter: string, candidateAfter: string) =>
    url({ ...scope, ...(rosterAfter ? { after: rosterAfter } : {}),
      ...(candidateAfter ? { studentAfter: candidateAfter } : {}) });
  const visibleCandidateCursor = canManage && !placement ? studentAfter.data : '';
  const canReadAttendance = canAccessAttendance(school.permissions);
  const canViewAttendance = classQuery && canReadAttendance && !placementTemporarilyUnavailable && !initialRosterUnavailable;
  const canViewClassStaff = !placement && canInspectClassStaff(school.permissions);
  const selectedClassStaff = canViewClassStaff && year && selectedClass && selectedClass.yearId===year.id
    ? classStaffPath({school:school.id,year:year.id,cls:selectedClass.id}) : null;
  const recordedClassQuery = year && !selectedClass && currentClassChoice ? { year: year.id, class: currentClassChoice.id } : null;
  const recordedAttendanceReturn = recordedClassQuery && canReadAttendance && placement
    ? await sealAttendancePlacementReturn(key(), token, {
      school: school.id, year: recordedClassQuery.year, classId: recordedClassQuery.class,
    }, placement) : null;
  const attendanceHref = (scope: {year: string; class: string}, returnTicket?: string | null) =>
    '/workspace/' + school.id + '/attendance?' + new URLSearchParams({
      ...scope, ...(returnTicket ? { fromPlacement: returnTicket } : {}),
    });
  const attendanceReturn = canViewAttendance && classQuery && placement && currentClass?.classId === classQuery.class
    ? await sealAttendancePlacementReturn(key(), token, {school:school.id, year:classQuery.year, classId:classQuery.class}, placement)
    : null;
  // Report term discovery rechecks the exact stored placement independently;
  // it does not depend on that class appearing in the capped class directory.
  const placementReport = admissionReturn && placementStudent && year && currentClass && !viewingDifferentClass &&
      canPreviewPlacementReport(school.permissions)
    ? placementReportUrl(school.id, await sealPlacementReport(key(), token, {
      school: school.id, year: year.id, classId: currentClass.classId, student: placementStudent.id,
    })) : null;

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link>
        {year && <><span aria-hidden="true">/</span><Link href={placement ? url({}) : base}>Academic setup</Link></>}
        {selectedClass && year && <><span aria-hidden="true">/</span><Link href={url({ year: year.id })}>{year.label}</Link></>}
      </nav>
      <p className="eyebrow">{year ? year.label : school.displayName}</p>
      <h1>{selectedClass ? selectedClass.label + ' · ' + selectedClass.section : year ? display.classPlural : 'Academic setup'}</h1>
      {placementStudent && <section className="panel" aria-label="Exact placement student">
        <p><strong>{currentClass || placementTemporarilyUnavailable || admissionYearNeedsRecheck || initialRosterUnavailable ? 'Student:' : 'Placing:'}</strong> {placementStudent.displayName} ({placementStudent.studentNumber})</p>
        {currentClass ? <p>{viewingDifferentClass
          ? 'This is not the student’s recorded class. Use the recorded class roster link if it is available.'
          : 'Placement is already recorded for this academic year.'}</p>
          : !placementTemporarilyUnavailable && !admissionYearNeedsRecheck && !initialRosterUnavailable && <p>Choose an existing academic year and class, then confirm the placement. Nothing is changed by choosing a class.</p>}
        <p><Link className="text-link" prefetch={false} href={'/workspace/' + school.id + '/students/' + placementStudent.id}>Back to this student record</Link></p>
        {admissionReturn && <p><Link className="text-link" prefetch={false} href={admissionReturn}>Back to this admission case</Link></p>}
        {placementReport && <p><Link className="text-link" prefetch={false} href={placementReport}>Check report-card terms for this placement</Link></p>}
      </section>}
      {classQuery && (selectedAgendaLink || canViewAttendance || selectedClassStaff) && <nav className="workspace-tools" aria-label="Class tools">
        {canViewAttendance && <Link className="button secondary" prefetch={attendanceReturn ? false : undefined}
          href={attendanceHref(classQuery, attendanceReturn)}>Class attendance{viewingDifferentClass && selectedClass
            ? <> for {selectedClass.label} · {display.sectionSingular} {selectedClass.section}</> : null} <span aria-hidden="true">→</span></Link>}
        {selectedAgendaLink && <a className="button secondary" href={selectedAgendaLink}>Class agenda <span aria-hidden="true">→</span></a>}
        {selectedClassStaff && <a className="button secondary" href={selectedClassStaff}>Inspect class staff assignments</a>}
      </nav>}
      {!year && !placement && canRead && canManage && <nav className="workspace-tools" aria-label="Academic planning tools">
        <Link className="button secondary" prefetch={false} href={'/workspace/' + school.id + '/academic-configuration-comparison'}>
          Compare academic year configuration
        </Link>
      </nav>}
      {!year && <div className="academic-layout">
        <section className="panel" aria-labelledby="years-heading">
          <h2 id="years-heading">Academic years</h2>
          {!canRead ? <p className="hint">Your account can add years but does not have permission to view the academic records.</p> :
            years.length ? <ul className="academic-list">{years.map((row) => <li key={row.id}>
              <div><strong>{row.label}</strong><p className="hint">{academicDate(row.startsOn)} to {academicDate(row.endsOn)}</p></div>
              <Link className="button secondary" aria-label={'View ' + display.classPlural.toLowerCase() + ' for ' + row.label}
                href={url({ year: row.id })} prefetch={placement ? false : undefined}>View {display.classPlural.toLowerCase()}</Link>
            </li>)}</ul> : <p className="hint">No academic years have been added yet.</p>}
          {years.length === 200 && <p className="hint">Showing the most recent 200 years.</p>}
        </section>
        {canRead && canManage && !placementStudent && <p><a className="button secondary" href={base+'/reviewed-year'}>Review a new academic year with the school</a></p>}
        {canManage && !placementStudent && <AcademicForm schoolId={school.id} change={{ kind: 'year' }}>
          <div><label htmlFor="year-name">Year name</label><input id="year-name" name="label" placeholder="2026–27" required maxLength={100} /></div>
          <div><label htmlFor="year-start">Start date</label><input id="year-start" name="startsOn" type="date" required min="1900-01-01" max="9999-12-31" /></div>
          <div><label htmlFor="year-end">End date</label><input id="year-end" name="endsOn" type="date" required min="1900-01-01" max="9999-12-31" /></div>
        </AcademicForm>}
      </div>}
      {yearQuery && admissionYearNeedsRecheck && <section className="panel" aria-labelledby="admission-year-placement-unverified">
        <h2 id="admission-year-placement-unverified">Check this academic year’s placement</h2>
        <p role="status">The recorded class could not be verified for this year. Nothing was changed.</p>
        <Link className="button secondary" href={url(yearQuery)} prefetch={false}>Check this academic year placement again</Link>
      </section>}
      {year && yearQuery && !selectedClass && !admissionYearNeedsRecheck && <div className="academic-layout">
        <section className="panel" aria-labelledby="classes-heading">
          {placementStudent && currentClass && <section className="panel" aria-labelledby="recorded-year-placement">
            <h2 id="recorded-year-placement">Recorded class for this year</h2>
            <p>{currentClass.classLabel} · Section {currentClass.section}</p>
            {recordedClassQuery ? <div className="workspace-tools">
              <Link className="button secondary" href={url(recordedClassQuery)} prefetch={false}>Open recorded class roster</Link>
              {recordedAttendanceReturn && <Link className="button secondary"
                href={attendanceHref(recordedClassQuery, recordedAttendanceReturn)} prefetch={false}>Open recorded class attendance</Link>}
            </div> : <p className="hint">The recorded class is not in the available class list.</p>}
          </section>}
          {placementStudent && placementState?.kind === 'unverified' &&
            <p role="status" className="hint">The recorded class could not be verified for this year.</p>}
          <h2 id="classes-heading">{display.classSingular} and {display.sectionSingular.toLowerCase()} list</h2>
          {classList.length ? <ul className="academic-list">{classList.map((row) => <li key={row.id}>
            <div><strong>{row.label}</strong><p className="hint">{display.sectionSingular} {row.section}</p></div>
            <div className="workspace-tools">
              {canSeeStudents && <Link className="button secondary"
                aria-label={(placementStudent && !currentClass ? 'Choose class for placement: ' : 'View roster for ') + row.label + ' section ' + row.section}
                href={url({ ...yearQuery, class: row.id })} prefetch={placement ? false : undefined}>
                {placementStudent && !currentClass ? 'Choose class for placement' : 'View roster'}</Link>}
              {classAgendaLinks.has(row.id) && <a className="button secondary" href={classAgendaLinks.get(row.id)}
                aria-label={'Class agenda for ' + row.label + ' section ' + row.section}>Class agenda</a>}
              {canViewClassStaff && row.yearId===year.id && <a className="button secondary"
                href={classStaffPath({school:school.id,year:year.id,cls:row.id})}
                aria-label={'Inspect class staff for '+row.label+' section '+row.section}>Inspect class staff assignments</a>}
            </div>
          </li>)}</ul> : <p className="hint">No {display.classPlural.toLowerCase()} have been added for this year yet.</p>}
          {!canSeeStudents && <p className="hint">Viewing rosters requires access to student records.</p>}
          {classList.length === 400 && <p className="hint">Showing the first 400 {display.classPlural.toLowerCase()}.</p>}
        </section>
        {canManage && !placementStudent && <AcademicForm key={year.id} schoolId={school.id} change={{ kind: 'class', yearId: year.id }}>
          <div><label htmlFor="class-name">{display.classSingular} name</label><input id="class-name" name="label" placeholder="Grade 5" required maxLength={100} /></div>
          <div><label htmlFor="class-section">{display.sectionSingular}</label><input id="class-section" name="section" placeholder="A" required maxLength={80} /></div>
        </AcademicForm>}
      </div>}
      {classQuery && placementTemporarilyUnavailable && <section className="panel" aria-labelledby="class-placement-unavailable">
        <h2 id="class-placement-unavailable">{placementState?.kind === 'unverified'
          ? 'Placement could not be verified' : 'Placement temporarily unavailable'}</h2>
        <p role="alert">The current placement could not be checked. Nothing was changed.</p>
        <a className="button secondary" href={pagedClassUrl(classQuery, after.data, '')}>Check this classroom placement again</a>
      </section>}
      {classQuery && initialRosterUnavailable && <section className="panel" aria-labelledby="admission-first-placement-roster-unavailable">
        <h2 id="admission-first-placement-roster-unavailable">Could not check this class roster</h2>
        <p role="alert">This roster could not be verified. No placement was made. You can check the same class again.</p>
        <a className="button secondary" href={pagedClassUrl(classQuery, after.data, '')}>Check this class roster again</a>
      </section>}
      {year && selectedClass && classQuery && !placementTemporarilyUnavailable && roster && <div className="academic-layout">
        <section className="panel" aria-labelledby="roster-heading">
          <h2 id="roster-heading">Class roster</h2>
          {!canSeeStudents ? <p className="hint">Your account does not have access to student records.</p> : <>
            {roster.length ? <div className="table-scroll academic-table" role="region" tabIndex={0} aria-label="Class roster table">
              <table><thead><tr><th scope="col">Student number</th><th scope="col">Name</th>
                {placementProvenanceLinks.size>0&&<th scope="col">Recorded placement</th>}
                {placementTransitionLinks.size>0&&<th scope="col">Transition context</th>}</tr></thead><tbody>
                {displayedRoster.map((row) => <tr key={row.id}><td>{row.studentNumber}</td><td>{row.displayName}</td>
                  {placementProvenanceLinks.size>0&&<td>{placementProvenanceLinks.has(row.id)&&
                    <a href={placementProvenanceLinks.get(row.id)}>View placement provenance</a>}</td>}
                  {placementTransitionLinks.size>0&&<td>{placementTransitionLinks.has(row.id)&&
                    <a href={placementTransitionLinks.get(row.id)} aria-label={'View placement transition context for '+row.displayName+' ('+row.studentNumber+')'}>View placement transition context</a>}</td>}</tr>)}
              </tbody></table>
            </div> : <p className="hint">No students are listed on this page.</p>}
            {(after.data || roster.length > DIRECTORY_LIMIT) && <nav className="workspace-tools academic-pages" aria-label="Class roster pages">
              {after.data && <Link className="button secondary" href={pagedClassUrl(classQuery, '', visibleCandidateCursor)}>First roster page</Link>}
              {roster.length > DIRECTORY_LIMIT && <Link className="button secondary" href={pagedClassUrl(classQuery, roster[DIRECTORY_LIMIT - 1].studentNumber, visibleCandidateCursor)}>Next roster page</Link>}
            </nav>}
          </>}
        </section>
        {canManage && canSeeStudents && <div>
          {currentClass ? <section className="panel" aria-labelledby="recorded-placement">
            <h2 id="recorded-placement">Placement already recorded</h2>
            <p role="status">This student is already placed in {currentClass.classLabel} · Section {currentClass.section} for {year.label}.
              No new placement was made.</p>
            {guardianFromPlacement && <p><a className="button secondary" href={guardianFromPlacement}>Continue to guardian setup</a></p>}
            {currentClassChoice && currentClassChoice.id !== selectedClass.id && <Link className="text-link" prefetch={false}
              href={url({ ...yearQuery, class: currentClassChoice.id })}>Open the recorded class roster</Link>}
          </section> : placementState?.kind === 'unverified' ? <section className="panel" aria-labelledby="placement-not-confirmed">
            <h2 id="placement-not-confirmed">Placement could not be verified</h2>
            <p role="status">The available records do not confirm whether this student has a placement for the selected year. No change was made.</p>
          </section> : candidates.length ? <AcademicForm key={selectedClass.id + ':' + (placementStudent?.id ?? studentAfter.data)} schoolId={school.id}
            change={{ kind: 'placement', yearId: year.id, classId: selectedClass.id, placement: placementReview }}>
            <div><label htmlFor="placement-student">Student</label><select id="placement-student" name="studentId" required defaultValue={placementStudent?.id ?? ''}>
              <option disabled value="">Choose a student</option>
              {candidates.slice(0, DIRECTORY_LIMIT).map((row) => <option key={row.id} value={row.id}>{row.studentNumber} · {row.displayName}</option>)}
            </select><p className="hint">A student can have one class placement per academic year. This form doesn’t transfer them from another class.</p></div>
          </AcademicForm> : <section className="panel"><h2>No students to place on this page</h2>
            <p className="hint">Open the <Link href={'/workspace/' + school.id}>student directory</Link> to see available records.</p></section>}
          {!placementStudent && (studentAfter.data || candidates.length > DIRECTORY_LIMIT) && <nav className="workspace-tools academic-pages" aria-label="Placement candidate pages">
            {studentAfter.data && <Link className="button secondary" href={pagedClassUrl(classQuery, after.data, '')}>First student options</Link>}
            {candidates.length > DIRECTORY_LIMIT && <Link className="button secondary" href={pagedClassUrl(classQuery, after.data, candidates[DIRECTORY_LIMIT - 1].studentNumber)}>Next student options</Link>}
          </nav>}
        </div>}
      </div>}
    </main>
  </div>;
}
