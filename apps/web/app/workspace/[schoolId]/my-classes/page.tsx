import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ZodError } from 'zod';
import { ApiError, attendanceRoster, classRoster, DIRECTORY_LIMIT, memberships } from '../../../../lib/api';
import { assignedClasses } from '../../../../lib/assigned-class-api';
import { AttendanceRosterResponseError, attendanceDateSchema, attendanceStatusLabels } from '../../../../lib/attendance-contracts';
import { sessionToken } from '../../../../lib/auth';
import { cursorSchema, schoolIdSchema } from '../../../../lib/contracts';
import { HOMEWORK_MANAGE, HOMEWORK_READ, homeworkUrl } from '../../../../lib/homework-contracts';
import homeworkStyles from '../homework/homework.module.css';
import { attendanceCorrectionOptions } from '../../../../lib/attendance-correction-api';
import { CORRECTIONS_DECIDE, CORRECTIONS_REQUEST, correctionsUrl } from '../../../../lib/attendance-correction-contracts';
import { attendanceBatchUrl } from '../../../../lib/attendance-batch-contracts';
import { readAttendanceWriteCapabilities } from '../../../../lib/attendance-batch-api';
import { ownRegularTimetablePath } from '../../../../lib/own-regular-timetable';
import { OWN_CONFERENCE_GRANT, ownConferencePath, ownConferenceScope } from '../../../../lib/own-assigned-conference-contracts';
import { EduverseMark } from '../../../mark';
import { ACTIVITY_READ, activityPath } from '../../../../lib/class-activity-contracts';
import { readActivityDay } from '../../../../lib/class-activity-api';
import { AssignedMarkForm } from './mark-form';

export const metadata: Metadata = { title: 'My classes', robots: { index: false, follow: false } };

async function checked<T>(load: Promise<T>) {
  try { return await load; }
  catch (error) {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
    throw error;
  }
}

type Query = { year?: string; class?: string; date?: string; after?: string };

export default async function MyClasses({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Query>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const query = await searchParams;
  const cursor = cursorSchema.safeParse(query.after ?? '');
  const classSelected = query.class !== undefined || query.year !== undefined;
  if (!id.success || !cursor.success || (classSelected && (!schoolIdSchema.safeParse(query.class).success ||
      !schoolIdSchema.safeParse(query.year).success)) || (!classSelected && (query.date !== undefined || query.after !== undefined))) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const school = (await checked(memberships(token))).find(({ id: schoolId }) => schoolId === id.data);
  if (!school) notFound();

  const assignments = await checked(assignedClasses(token, school.id));
  const group = assignments.find((item) => item.yearId === query.year && item.classId === query.class);
  if (classSelected && !group) notFound();
  if (query.date !== undefined && !group?.attendanceAvailable) notFound();
  const day = attendanceDateSchema.safeParse(query.date);
  const date = group && day.success && day.data >= group.startsOn && day.data <= group.endsOn ? day.data : null;
  const roster = group && query.date === undefined ? await checked(classRoster(token, school.id, group.yearId, group.classId, cursor.data)) : null;
  const marks = group && date ? await checked(attendanceRoster(token, school.id, group.yearId, group.classId, date, cursor.data)).catch((error: unknown) => {
    if (error instanceof AttendanceRosterResponseError) return null;
    throw error;
  }) : null;
  const scope = group && date ? { schoolId: school.id, yearId: group.yearId, classId: group.classId, date } : null;
  const [correctionPolicy, writeCapabilities] = await Promise.all([
    scope && marks && [CORRECTIONS_REQUEST, CORRECTIONS_DECIDE].some((key) => school.permissions.includes(key)) ?
      checked(attendanceCorrectionOptions(token, scope)) : null,
    // A class assignment alone does not prove that a selected school-local day permits writes.
    scope && marks && group?.canMarkAttendance ?
      readAttendanceWriteCapabilities(token, { ...scope, after: cursor.data, view: 'assigned' }).catch((error: unknown) => {
        if (error instanceof ApiError && error.status === 401) redirect('/workspace');
        if (error instanceof ApiError || error instanceof ZodError || error instanceof SyntaxError ||
            (error instanceof DOMException && error.name === 'TimeoutError') ||
            (error instanceof TypeError && error.message === 'fetch failed' && error.cause instanceof Error)) return null;
        throw error;
      }) : null,
  ]);
  const correctionOptions = correctionPolicy?.kind === 'available' ? correctionPolicy.capabilities : null;
  const correctionPolicyUnavailable = correctionPolicy?.kind === 'temporarily-unavailable';
  const requiresApproval = writeCapabilities?.requiresApprovalForExisting || correctionOptions?.requiresApprovalForExisting;
  const canMarkDate = !!writeCapabilities && !writeCapabilities.closed;
  const canEditRecorded = !correctionPolicyUnavailable && !requiresApproval;
  const next = (marks ?? roster)?.at(DIRECTORY_LIMIT - 1)?.studentNumber;
  const more = (marks ?? roster ?? []).length > DIRECTORY_LIMIT;
  const base = '/workspace/' + school.id + '/my-classes';
  const activityScope = group && school.permissions.includes(ACTIVITY_READ)
    ? {schoolId:school.id,yearId:group.yearId,classId:group.classId} : null;
  const showActivity = group && activityScope && await readActivityDay(token,activityScope,group.startsOn).then(()=>true,()=>false);
  const classUrl = (year: string, classId: string, day?: string, after?: string) =>
    base + '?' + new URLSearchParams({ year, class: classId, ...(day ? { date: day } : {}), ...(after ? { after } : {}) });

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link>
        {group && <><span aria-hidden="true">/</span><Link href={base}>My classes</Link></>}
      </nav>
      <p className="eyebrow">{group ? group.yearLabel : school.displayName}</p>
      <h1>{group ? group.label + ' · ' + group.section : 'My classes'}</h1>
      {!group && <section className="panel" aria-labelledby="assigned-classes">
        <h2 id="assigned-classes">Assigned classes</h2>
        {assignments.length ? <ul className="academic-list">{assignments.map((item) => <li key={item.yearId + ':' + item.classId}>
          <div><strong>{item.label} · {item.section}</strong><p className="hint">{item.yearLabel}</p></div>
          <div className={homeworkStyles.inlineActions}><Link className="button secondary" aria-label={'View ' + item.label + ' section ' + item.section + ' for ' + item.yearLabel}
            href={classUrl(item.yearId, item.classId)} prefetch={false}>View class</Link>
          {school.permissions.includes(OWN_CONFERENCE_GRANT)&&ownConferenceScope.safeParse({schoolId:school.id,yearId:item.yearId,classId:item.classId}).success&&<Link className="button secondary" prefetch={false}
            aria-label={'My conference schedule for '+item.label+' section '+item.section+', '+item.yearLabel}
            href={ownConferencePath({schoolId:school.id,yearId:item.yearId,classId:item.classId})}>My conference schedule</Link>}
          {[HOMEWORK_READ, HOMEWORK_MANAGE].some((key) => school.permissions.includes(key)) &&
            <Link className="button secondary" href={homeworkUrl({ schoolId: school.id, yearId: item.yearId, classId: item.classId })}
              aria-label={'Open homework for ' + item.label + ' section ' + item.section} prefetch={false}>Homework</Link>}</div>
        </li>)}</ul> : <p className="hint">No classes are assigned to your account in this school.</p>}
      </section>}
      {group && <nav className="workspace-tools" aria-label="Assigned class tools"><Link className="button secondary"
        href={'/workspace/' + school.id + '/timetable?' + new URLSearchParams({ year: group.yearId, class: group.classId })}>View timetable</Link>
        <Link className="button secondary" prefetch={false}
          href={ownRegularTimetablePath({ schoolId: school.id, yearId: group.yearId, classId: group.classId })}>My regular periods</Link>
        {school.permissions.includes(OWN_CONFERENCE_GRANT)&&ownConferenceScope.safeParse({schoolId:school.id,yearId:group.yearId,classId:group.classId}).success&&<Link className="button secondary" prefetch={false}
          href={ownConferencePath({schoolId:school.id,yearId:group.yearId,classId:group.classId})}>My conference schedule</Link>}
        {group.attendanceAvailable&&<a className="button secondary" href={'/workspace/'+school.id+'/attendance-summary/'+group.yearId+'/'+group.classId}>Recorded historical attendance summary</a>}
        {showActivity&&activityScope&&<a className="button secondary" href={activityPath(activityScope)}>Class activity log</a>}
      </nav>}
      {group?.attendanceAvailable && <form className="panel attendance-date" method="get" action={base} aria-label="Choose attendance date">
        <input type="hidden" name="year" value={group.yearId} /><input type="hidden" name="class" value={group.classId} />
        <div><label htmlFor="assigned-date">Attendance date</label><input id="assigned-date" name="date" type="date"
          min={group.startsOn} max={group.endsOn} defaultValue={date ?? ''} required /></div>
        <button className="button" type="submit">View attendance</button>
        {query.date !== undefined && !date && <p className="alert" role="alert">Choose a valid date within this academic year.</p>}
        {query.date !== undefined && <Link className="button secondary" href={classUrl(group.yearId, group.classId)}>Back to class roster</Link>}
      </form>}
      {group && roster && <section className="panel attendance-roster" aria-labelledby="assigned-roster">
        <h2 id="assigned-roster">Class roster</h2>
        {roster.length ? <div className="table-scroll academic-table" tabIndex={0} role="region" aria-label="Class roster table">
          <table><thead><tr><th scope="col">Student number</th><th scope="col">Name</th></tr></thead><tbody>
            {roster.slice(0, DIRECTORY_LIMIT).map((row) => <tr key={row.id}><td>{row.studentNumber}</td><td>{row.displayName}</td></tr>)}
          </tbody></table></div> : <p className="hint">No students are listed on this page.</p>}
      </section>}
      {group && date && !marks && <section className="panel" aria-labelledby="unverified-assigned-attendance">
        <h2 id="unverified-assigned-attendance">Attendance roster could not be verified</h2>
        <p role="status">No marks are shown or editable until the roster is verified.</p>
        <a className="button secondary" href={classUrl(group.yearId, group.classId, date, cursor.data)}>Reload attendance</a>
      </section>}
      {group && date && marks && <section className="panel attendance-roster" aria-labelledby="assigned-attendance">
        <h2 id="assigned-attendance">Attendance for <time dateTime={date}>{date}</time></h2>
        {scope && canMarkDate && !correctionPolicyUnavailable && <p><a className="button secondary" href={attendanceBatchUrl(scope, 'assigned', cursor.data)}>Batch attendance</a></p>}
        {scope && correctionOptions && <p><a className="button secondary" href={correctionsUrl(scope)}>Attendance corrections</a></p>}
        {correctionPolicyUnavailable && <p className="hint" role="status">
          The correction policy could not be loaded. Recorded marks are read-only here until it is available.{' '}
          <a href={classUrl(group.yearId, group.classId, date, cursor.data)}>Reload attendance</a>
        </p>}
        {canMarkDate && requiresApproval && <p className="hint">Existing marks require an approved correction. New marks still use the attendance form.</p>}
        {writeCapabilities?.closed && <p className="hint" role="status">Attendance marking is closed for this day. The roster is read-only.</p>}
        {group.canMarkAttendance && !writeCapabilities && <p className="hint" role="status">
          Attendance marking availability could not be verified. The roster is read-only.{' '}
          <a href={classUrl(group.yearId, group.classId, date, cursor.data)}>Reload attendance</a>
        </p>}
        {!group.canMarkAttendance && <p className="hint">Your class assignment lets you view attendance, but not change it.</p>}
        {marks.length ? <ul className="attendance-list">{marks.slice(0, DIRECTORY_LIMIT).map((row) => {
          const mark = row.status === null ? undefined : { studentId: row.studentId, status: row.status, revision: row.revision };
          return <li key={row.studentId}><div><strong>{row.displayName}</strong><p className="hint">Student number: {row.studentNumber}</p></div>
            <div><p className="attendance-status">{mark ? attendanceStatusLabels[mark.status] : 'Not marked'}</p>
              {canMarkDate && (!mark || canEditRecorded) && <AssignedMarkForm
                key={[school.id, group.yearId, group.classId, date, cursor.data, row.studentId].join(':')} studentName={row.displayName + ' (' + row.studentNumber + ')'}
                context={{ schoolId: school.id, yearId: group.yearId, classId: group.classId, date, studentId: row.studentId }} current={mark} initialOnly={!canEditRecorded} />}
            </div></li>;
        })}</ul> : <p className="hint">No students are listed on this page.</p>}
      </section>}
      {group && (roster || marks) && (cursor.data || more) && <nav className="workspace-tools academic-pages" aria-label="Class pages">
        {cursor.data && <Link className="button secondary" href={classUrl(group.yearId, group.classId, date ?? undefined)}>First page</Link>}
        {more && next && <Link className="button secondary" href={classUrl(group.yearId, group.classId, date ?? undefined, next)}>Next page</Link>}
      </nav>}
    </main>
  </div>;
}
