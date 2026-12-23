import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { academicClasses, academicYears, ApiError, attendanceRoster, DIRECTORY_LIMIT, memberships } from '../../../../lib/api';
import { ATTENDANCE_MANAGE, AttendanceRosterResponseError, attendanceDateSchema, attendanceStatusLabels, canAccessAttendance } from '../../../../lib/attendance-contracts';
import { attendancePlacementReturnToken, openAttendancePlacementReturn } from '../../../../lib/attendance-placement-return';
import { canOpenAcademicPlacement } from '../../../../lib/academic-placement-entry';
import { key, sessionToken } from '../../../../lib/auth';
import { cursorSchema, schoolIdSchema } from '../../../../lib/contracts';
import { attendanceCorrectionOptions } from '../../../../lib/attendance-correction-api';
import { CORRECTIONS_DECIDE, CORRECTIONS_REQUEST, correctionExactCursor, correctionQuery, correctionsUrl } from '../../../../lib/attendance-correction-contracts';
import { readAttendanceWriteCapabilities } from '../../../../lib/attendance-batch-api';
import { attendanceBatchUrl } from '../../../../lib/attendance-batch-contracts';
import { EduverseMark } from '../../../mark';
import { MarkEditor } from './row';

export const metadata: Metadata = { title: 'Class attendance', robots: { index: false, follow: false }, referrer: 'no-referrer' };

async function checked<T>(request: Promise<T>) {
  try {
    return await request;
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
    throw error;
  }
}

export default async function ClassAttendance({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<{ year?: string; class?: string; date?: string; after?: string; fromPlacement?: string }>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const query = await searchParams;
  const yearId = schoolIdSchema.safeParse(query.year);
  const classId = schoolIdSchema.safeParse(query.class);
  const cursor = cursorSchema.safeParse(query.after ?? '');
  if (!id.success || !yearId.success || !classId.success || !cursor.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const school = (await checked(memberships(token))).find((item) => item.id === id.data);
  if (!school || !canAccessAttendance(school.permissions)) notFound();

  const [years, classes] = await Promise.all([
    checked(academicYears(token, school.id)), checked(academicClasses(token, school.id, yearId.data)),
  ]);
  const matchingYears = years.filter((item) => item.id.toLowerCase() === yearId.data.toLowerCase());
  const matchingClasses = classes.filter((item) => item.id.toLowerCase() === classId.data.toLowerCase());
  const year = matchingYears.find((item) => item.id === yearId.data);
  const classRecord = matchingClasses.find((item) => item.id === classId.data && item.yearId === yearId.data);
  if (!year || !classRecord) notFound();
  const rawReturn = attendancePlacementReturnToken.safeParse(query.fromPlacement);
  const placement = rawReturn.success && canOpenAcademicPlacement(school.permissions)
    ? await openAttendancePlacementReturn(key(), token, {school:school.id, year:year.id, classId:classRecord.id}, rawReturn.data)
    : null;
  const usingPlacement = placement && rawReturn.success ? rawReturn.data : null;
  const parsed = attendanceDateSchema.safeParse(query.date);
  if (matchingYears.length !== 1 || matchingClasses.length !== 1 || year.startsOn > year.endsOn) {
    // A session-bound return ticket preserves navigation only. Prove the selected scope
    // and roster afresh on retry before showing a learner or any attendance controls.
    const retry = '/workspace/' + school.id + '/attendance?' + new URLSearchParams({
      year: yearId.data, class: classId.data, ...(parsed.success ? { date: parsed.data } : {}),
      ...(cursor.data ? { after: cursor.data } : {}),
      ...(usingPlacement ? { fromPlacement: usingPlacement } : {}),
    });
    return <div className="page-shell"><main id="content" className="workspace-main">
      <section className="panel" aria-labelledby="unverified-attendance-scope">
        <h1 id="unverified-attendance-scope">Attendance scope could not be verified</h1>
        <p role="status">No marks are shown until the selected academic year and class can be verified.</p>
        <a className="button secondary" href={retry}>Reload attendance</a>
      </section>
    </main></div>;
  }
  const inYear = parsed.success && parsed.data >= year.startsOn && parsed.data <= year.endsOn;
  const date = inYear ? parsed.data : null;
  const roster = date ? await checked(attendanceRoster(token, school.id, year.id, classRecord.id, date, cursor.data)).catch((error: unknown) => {
    if (error instanceof AttendanceRosterResponseError) return null;
    // Recover the verified admissions handoff without changing the ordinary
    // roster's failure policy or treating a temporary outage as an empty class.
    if (placement && (
      (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
      (error instanceof DOMException && error.name === 'TimeoutError')
    )) return null;
    throw error;
  }) : null;
  const scope = date ? { schoolId: school.id, yearId: year.id, classId: classRecord.id, date } : null;
  const canMark = school.permissions.includes(ATTENDANCE_MANAGE);
  const [correctionPolicy, writeCapabilities] = await Promise.all([
    scope && roster && [CORRECTIONS_REQUEST, CORRECTIONS_DECIDE].some((key) => school.permissions.includes(key)) ?
      checked(attendanceCorrectionOptions(token, scope)) : null,
    // The direct writer's policy is independent of permission to request or decide a correction.
    scope && roster && canMark ?
      readAttendanceWriteCapabilities(token, { ...scope, after: '', view: 'school' }).catch((error: unknown) => {
        if (error instanceof ApiError && error.status === 401) redirect('/workspace');
        return null;
      }) : null,
  ]);
  const correctionOptions = correctionPolicy?.kind === 'available' ? correctionPolicy.capabilities : null;
  const correctionPolicyUnavailable = correctionPolicy?.kind === 'temporarily-unavailable';
  const requiresApproval = writeCapabilities?.requiresApprovalForExisting || correctionOptions?.requiresApprovalForExisting;
  const canMarkDate = canMark && !!writeCapabilities && !writeCapabilities.closed;
  const canEditRecorded = !correctionPolicyUnavailable && !requiresApproval;
  const pageRows = (roster ?? []).slice(0, DIRECTORY_LIMIT);
  const classQuery = { year: year.id, class: classRecord.id };
  const workspace = '/workspace/' + school.id;
  const placementRow = placement ? pageRows.find((row) => row.studentId === placement.studentId) : undefined;
  const placementAnchor = 'student-from-placement';
  const correctionMarkAfter = placementRow?.status && placementRow.revision !== null &&
      placementRow.revision < Number.MAX_SAFE_INTEGER && correctionOptions?.canRequest &&
      school.permissions.includes(CORRECTIONS_REQUEST)
    ? correctionExactCursor(placementRow.studentId) : null;
  // The authorized correction picker orders recorded marks by UUID, not roster
  // student number. Open its ordinary exact selection only for a valid predecessor.
  const markAfter = correctionQuery.shape.markAfter.safeParse(correctionMarkAfter);
  const placementCorrection = scope && placementRow && markAfter.success && markAfter.data
    ? correctionsUrl(scope, { markAfter: markAfter.data, student: placementRow.studentId }) : null;
  const classPath = workspace + '/academics?' + new URLSearchParams({ ...classQuery, ...(placement ? { placement:placement.selection } : {}) });
  const attendancePath = workspace + '/attendance';
  const pageUrl = (date: string, after?: string) => attendancePath + '?' + new URLSearchParams({
    ...classQuery, date, ...(after ? { after } : {}), ...(usingPlacement ? { fromPlacement: usingPlacement } : {}),
  });

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={workspace}>{school.displayName}</Link>
        <span aria-hidden="true">/</span><Link href={classPath} prefetch={placement ? false : undefined}>{classRecord.label} · {classRecord.section}</Link>
      </nav>
      <p className="eyebrow">{year.label} · {classRecord.label} · Section {classRecord.section}</p>
      <h1>Class attendance</h1>
      <p><a className="button secondary" href={workspace+'/attendance-summary/'+year.id+'/'+classRecord.id}>Recorded historical attendance summary</a></p>
      <form className="panel attendance-date" action={attendancePath} method="get" aria-label="Choose attendance date">
        <input type="hidden" name="year" value={year.id} /><input type="hidden" name="class" value={classRecord.id} />
        {usingPlacement && <input type="hidden" name="fromPlacement" value={usingPlacement} />}
        <div><label htmlFor="attendance-date">Attendance date</label>
          <input id="attendance-date" name="date" type="date" min={year.startsOn} max={year.endsOn} defaultValue={date ?? ''} required />
          <p className="hint">Academic year: {year.startsOn} to {year.endsOn}. Future dates cannot be marked in the school’s time zone.</p>
        </div>
        <button className="button" type="submit">View attendance</button>
        {query.date !== undefined && !date && <p className="alert" role="alert">Choose a valid date within this academic year.</p>}
      </form>

      {date && !roster && <section className="panel" aria-labelledby="unverified-attendance">
        <h2 id="unverified-attendance">Attendance roster could not be verified</h2>
        <p role="status">No marks are shown or editable until the roster is verified.</p>
        <a className="button secondary" href={pageUrl(date, cursor.data)}>Reload attendance</a>
      </section>}
      {date && roster && <section className="panel attendance-roster" aria-labelledby="attendance-heading">
        <h2 id="attendance-heading">Attendance for <time dateTime={date}>{date}</time></h2>
        {placement && (placementRow ?
          <p><a className="text-link" href={'#' + placementAnchor}>Jump to student from placement</a></p> :
          <p className="hint">The student from placement is not on this roster page.</p>)}
        {scope && canMarkDate && !correctionPolicyUnavailable && <p><a className="button secondary" href={attendanceBatchUrl(scope, 'school')}>Batch attendance</a></p>}
        {scope && correctionOptions && <p><a className="button secondary" href={correctionsUrl(scope)}>Attendance corrections</a></p>}
        {canMarkDate && correctionPolicyUnavailable && <p className="hint" role="status">
          The correction policy could not be loaded. Recorded marks are read-only here until it is available.{' '}
          <a href={pageUrl(date, cursor.data)}>Reload attendance</a>
        </p>}
        {canMarkDate && requiresApproval && <p className="hint">Existing marks require an approved correction. New marks still use the attendance form.</p>}
        {writeCapabilities?.closed && <p className="hint" role="status">Attendance marking is closed for this day. The roster is read-only.</p>}
        {canMark && !writeCapabilities && <p className="hint" role="status">Attendance marking availability could not be verified. The roster is read-only.{' '}
          <a href={pageUrl(date, cursor.data)}>Reload attendance</a>
        </p>}
        {!canMark && <p className="hint">Your account can view attendance but cannot edit it.</p>}
        {pageRows.length ? <ul className="attendance-list">{pageRows.map((row) => {
          const mark = row.status === null ? undefined : { studentId: row.studentId, status: row.status, revision: row.revision };
          const isPlacementRow = row.studentId === placementRow?.studentId;
          return <li key={row.studentId} id={isPlacementRow ? placementAnchor : undefined} tabIndex={isPlacementRow ? -1 : undefined}>
            <div><strong>{row.displayName}</strong><p className="hint">Student number: {row.studentNumber}</p></div>
            <div><p className="attendance-status">{mark ? attendanceStatusLabels[mark.status] : 'Not marked'}</p>
              {isPlacementRow && placementCorrection && <a className="text-link" href={placementCorrection}>Open correction for this recorded mark</a>}
              {canMarkDate && (!mark || canEditRecorded) && <MarkEditor key={date + ':' + row.studentId} studentName={row.displayName + ' (' + row.studentNumber + ')'}
                context={{ schoolId: school.id, yearId: year.id, classId: classRecord.id, date, studentId: row.studentId }} current={mark} initialOnly={!canEditRecorded} />}
            </div>
          </li>;
        })}</ul> : <p className="hint">No students are listed on this roster page.</p>}
        {(cursor.data || roster.length > DIRECTORY_LIMIT) && <nav className="workspace-tools academic-pages" aria-label="Attendance roster pages">
          {cursor.data && <Link className="button secondary" href={pageUrl(date)}>First roster page</Link>}
          {roster.length > DIRECTORY_LIMIT && <Link className="button secondary" href={pageUrl(date, pageRows.at(-1)!.studentNumber)}>Next roster page</Link>}
        </nav>}
      </section>}
    </main>
  </div>;
}
