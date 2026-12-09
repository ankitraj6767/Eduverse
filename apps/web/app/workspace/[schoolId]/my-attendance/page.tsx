import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { attendanceStatusLabels } from '../../../../lib/attendance-contracts';
import { calendarDay } from '../../../../lib/calendar-event-contracts';
import { familyAttendance, IncompleteFamilyAttendancePageError } from '../../../../lib/family-attendance-api';
import {
  attendanceSelection, FAMILY_ATTENDANCE_PAGE, familyAttendanceOwner, familyAttendanceRange, familyAttendanceUrl,
  linkedAttendancePointUrl, type FamilyAttendanceOwner, type FamilyAttendanceRange,
} from '../../../../lib/family-attendance-contracts';
import { familyReportUrl } from '../../../../lib/family-report-card-contracts';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import { RetainedAttendanceGuard } from './history-guard';
import styles from './attendance.module.css';

export const metadata: Metadata = { title: 'My attendance', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

function optionalLink<T>(result: Promise<T>) {
  return result.catch((error: unknown) => {
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) return null;
    throw error;
  });
}
function isInterruptedOwnAttendancePageRead(error: unknown) {
  if (!(error instanceof TypeError) || error.message !== 'terminated') return false;
  const cause: unknown = error.cause;
  return typeof cause === 'object' && cause !== null && 'code' in cause && cause.code === 'UND_ERR_SOCKET';
}
function Pages({ first, next, label }: { first?: string; next?: string; label: string }) {
  return first || next ? <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav> : null;
}

export default async function MyAttendancePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const raw = await searchParams;
  const owner = familyAttendanceOwner.safeParse(raw);
  if (!owner.success) notFound();
  const { mode, child, childAfter } = owner.data;
  const selection = attendanceSelection(raw);
  // A child's result cursor cannot be carried to the unselected chooser.
  const chooserDates = mode === 'children' && !child && selection.kind === 'valid' && !selection.range.after
    ? { from: selection.range.from, to: selection.range.to } : undefined;
  if (selection.kind !== 'empty' && !(mode === 'student' || child || chooserDates)) notFound();
  const [own, links] = await academicView(Promise.all([
    mode !== 'children' ? optionalLink(ownStudent(token, school.id)) : null,
    mode !== 'student' ? optionalLink(linkedChildren(token, school.id, childAfter, mode === 'children' ? CHILD_PAGE_SIZE + 1 : 1)) : null,
  ]));
  if ((!mode && !own && !links?.length) || (mode === 'student' && !own) || (mode === 'children' && links === null)) notFound();
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selectedChild = child ? children.find(({ studentId }) => studentId === child) : null;
  if (child && !selectedChild) notFound();
  const confirmed = mode === 'student' || !!selectedChild;
  const range = selection.kind === 'valid' ? selection.range : null;
  const restartRange = selectedChild && selection.kind === 'invalid' && raw.after !== undefined
    ? familyAttendanceRange.safeParse({ from: raw.from, to: raw.to })
    : null;
  const result = confirmed && range ? await academicView(familyAttendance(token, school.id, range, child)
    .then((rows) => ({ kind: 'available', rows } as const))
    .catch((error: unknown) => {
      if (error instanceof ApiError && error.status === 403) return { kind: 'unavailable' } as const;
      if (error instanceof IncompleteFamilyAttendancePageError ||
          (mode === 'student' && isInterruptedOwnAttendancePageRead(error)) ||
          (error instanceof ApiError && error.status >= 500 && error.status < 600) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return { kind: 'temporary' } as const;
      throw error;
    })) : null;
  // Do not redisplay a linked name from the earlier chooser response when
  // the exact attendance read could not confirm the selection's records.
  const ownerContext = confirmed && (!result || result.kind === 'available')
    ? selectedChild ? <>Linked child: <strong>{selectedChild.displayName}</strong></> : 'Your own attendance'
    : null;
  const records = result?.kind === 'available' ? result.rows : null;
  const page = records?.slice(0, FAMILY_ATTENDANCE_PAGE) ?? [];
  // Only the first complete response without a lookahead covers the selected range.
  const counts = range && !range.after && result?.kind === 'available' &&
    page.length > 0 && result.rows.length === page.length
    ? page.reduce((totals, { status }) => { totals[status]++; return totals; },
      { PRESENT: 0, ABSENT: 0, LATE: 0, EXCUSED: 0 })
    : null;
  const last = page.at(-1);
  const lastChild = children.at(-1);
  const root = familyAttendanceUrl(school.id);
  const toOwner = (scope: FamilyAttendanceOwner, dates?: FamilyAttendanceRange) => familyAttendanceUrl(school.id, scope, dates);
  const initialFrom = calendarDay.safeParse(raw.from);
  const initialTo = calendarDay.safeParse(raw.to);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="My attendance" caption="Private school portal"
    beforeMain={<RetainedAttendanceGuard />}>
    <p className="lead">View recorded attendance by school-local date. Days without a mark are omitted.</p>
    {!mode && <section className={'panel ' + styles.panel}><h2>Choose whose attendance to view</h2>
      <div className={styles.controls}>
        {own && <a className="button" href={toOwner({ mode: 'student' })}>View my attendance</a>}
        {!!links?.length && <a className="button secondary" href={toOwner({ mode: 'children' })}>Choose a linked child</a>}
      </div>
    </section>}
    {mode === 'children' && !selectedChild && <section className={'panel ' + styles.panel}>
      <p><a className="button secondary" href={root}>Back to attendance choices</a></p>
      <h2>Choose a linked child</h2>
      {chooserDates && <p id="attendance-chooser-dates">School-local dates: <time dateTime={chooserDates.from}>{chooserDates.from}</time>
        {' to '}<time dateTime={chooserDates.to}>{chooserDates.to}</time></p>}
      {children.length ? <ul className="academic-list">{children.map((row) => <li key={row.studentId}>
        <strong>{row.displayName}</strong><a className="button secondary" aria-label={'View attendance for ' + row.displayName}
          aria-describedby={chooserDates ? 'attendance-chooser-dates' : undefined}
          href={toOwner({ mode, child: row.studentId, childAfter }, chooserDates)}>View attendance</a>
      </li>)}</ul> : <p>No linked children are available on this page.</p>}
      <Pages label="Linked children pages" first={childAfter && toOwner({ mode }, chooserDates)}
        next={links && links.length > CHILD_PAGE_SIZE && lastChild ? toOwner({ mode, childAfter: lastChild.studentId }, chooserDates) : undefined} />
    </section>}
    {confirmed && <section className={'panel ' + styles.panel} aria-labelledby="family-attendance-range">
      <p><a className="button secondary" href={mode === 'children' ? toOwner({ mode, childAfter }) : root}>
        {mode === 'children' ? 'Choose another linked child' : 'Back to attendance choices'}
      </a></p>
      <h2 id="family-attendance-range">Choose a date range</h2>
      {ownerContext && <p className="hint" id="family-attendance-date-owner">{ownerContext}</p>}
      <form method="get" action={root} className={styles.form} aria-label="Choose attendance dates"
        aria-describedby={ownerContext ? 'family-attendance-date-owner' : undefined}>
        <input type="hidden" name="mode" value={mode} />
        {child && <input type="hidden" name="child" value={child} />}
        {childAfter && <input type="hidden" name="childAfter" value={childAfter} />}
        <label>From date<input name="from" type="date" required min="1900-01-01" max="9999-12-31" defaultValue={initialFrom.data} /></label>
        <label>To date<input name="to" type="date" required min="1900-01-01" max="9999-12-31" defaultValue={initialTo.data} /></label>
        <button className="button" type="submit">Show recorded attendance</button>
      </form>
      <p className="hint">Both dates are inclusive. Choose an end date no more than 366 days after the start.</p>
      {selection.kind === 'invalid' && (restartRange?.success ? <>
        <p role="alert" className="alert">This attendance page bookmark is no longer usable.</p>
        <p><a className="button secondary" href={familyAttendanceUrl(school.id, owner.data, restartRange.data)}>
          Start at the first attendance page
        </a></p>
      </> : <p role="alert" className="alert">Choose valid dates in order, no more than 366 days apart.</p>)}
    </section>}
    {range && result && <section className={'panel ' + styles.panel + ' ' + styles.results} aria-labelledby="family-attendance-results">
      <h2 id="family-attendance-results">Recorded attendance</h2>
      {ownerContext && <p className="hint" id="family-attendance-result-owner">{ownerContext}</p>}
      <p className="hint"><time dateTime={range.from}>{range.from}</time> to <time dateTime={range.to}>{range.to}</time> · School local dates</p>
      {selectedChild && result.kind === 'available' && <>
        <p><a className="button secondary"
          href={toOwner({ mode: 'children', childAfter }, { from: range.from, to: range.to })}>Choose another linked child for these dates</a></p>
        <p><a className="button secondary" referrerPolicy="no-referrer"
          href={familyReportUrl(school.id, { mode: 'children', child: selectedChild.studentId, childAfter })}>View released report cards for this linked child</a></p>
      </>}
      {counts && <section aria-labelledby="recorded-attendance-summary">
        <h3 id="recorded-attendance-summary">Summary of recorded marks</h3>
        <p>{page.length} recorded {page.length === 1 ? 'mark' : 'marks'} in this view</p>
        <dl>{(Object.keys(counts) as Array<keyof typeof counts>).map((status) =>
          <div key={status}><dt>{attendanceStatusLabels[status]}</dt><dd>{counts[status]}</dd></div>)}</dl>
      </section>}
      {result.kind === 'temporary' ? <>
        <p role="status" id="family-attendance-retry-status">Recorded attendance for these dates could not be loaded right now.</p>
        <a className="button secondary" href={familyAttendanceUrl(school.id, owner.data, range)}
          aria-describedby="family-attendance-retry-status">Retry this attendance page</a>
      </> :
        result.kind === 'unavailable' ? <p role="status">Attendance is not available for this workspace.</p> : page.length ?
        <div className={'table-scroll ' + styles.table} tabIndex={0} role="region" aria-label="Recorded attendance table" aria-describedby="family-attendance-result-owner">
          <table><thead><tr><th scope="col">Date</th><th scope="col">Attendance</th><th scope="col">Class</th><th scope="col">Academic year</th>
            {confirmed && <th scope="col">Mark details</th>}</tr></thead>
            <tbody>{page.map((row) => <tr key={row.cursor}><th scope="row"><time dateTime={row.date}>{row.date}</time></th>
              <td>{attendanceStatusLabels[row.status]}</td><td>{row.classLabel} · Section {row.section}</td><td>{row.yearLabel}</td>
              {confirmed && <td>{selectedChild
                ? <a className="text-link" referrerPolicy="no-referrer"
                  href={linkedAttendancePointUrl(school.id, selectedChild.studentId, row.date, row.cursor.slice(11), childAfter)}
                  aria-label={'Check recorded attendance for ' + selectedChild.displayName + ', ' + row.date + ', ' + row.yearLabel}>
                  Check this mark
                </a>
                : <a className="text-link" href={root + '/' + row.date + '/' + row.cursor.slice(11)}
                  aria-label={'Check recorded attendance for ' + row.date + ', ' + row.yearLabel}>Check this mark</a>}
              </td>}</tr>)}</tbody>
          </table>
        </div> : <p>{range.after ? 'No more attendance marks on this page.' : 'No attendance marks are recorded for this range.'}</p>}
      {records !== null && <Pages label="Attendance pages"
        first={range.after && familyAttendanceUrl(school.id, owner.data, { from: range.from, to: range.to })}
        next={records.length > FAMILY_ATTENDANCE_PAGE && last ?
          familyAttendanceUrl(school.id, owner.data, { ...range, after: last.cursor }) : undefined} />}
    </section>}
  </HomeworkFrame>;
}
