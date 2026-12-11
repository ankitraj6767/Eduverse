import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../../lib/api';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import {
  attendanceCorrectionCapabilities, attendanceCorrections, attendanceCorrectionSourceMarks,
} from '../../../../../lib/attendance-correction-api';
import {
  CORRECTION_PAGE, CORRECTIONS_DECIDE, CORRECTIONS_REQUEST, correctionQuery, correctionReceiptPath, correctionsUrl,
} from '../../../../../lib/attendance-correction-contracts';
import { attendanceStatusLabels, canAccessAttendance } from '../../../../../lib/attendance-contracts';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../exams/exam.module.css';
import { DecideMarkCorrection, RequestMarkCorrection } from './forms';

export const metadata: Metadata = { title: 'Attendance corrections', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';
const states = { PENDING: 'Awaiting review', APPROVED: 'Approved', REJECTED: 'Rejected' };

function recoverCorrectionRead(error: unknown): null {
  if ((error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
      (error instanceof DOMException && error.name === 'TimeoutError')) return null;
  throw error;
}

function Pages({ first, next, label }: { first?: string; next?: string; label: string }) {
  return first || next ? <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav> : null;
}
export default async function AttendanceCorrectionsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (![CORRECTIONS_REQUEST, CORRECTIONS_DECIDE].some((key) => school.permissions.includes(key))) notFound();
  const raw = correctionQuery.safeParse(await searchParams);
  if (!raw.success) notFound();
  const { year, class: classId, date, after, markAfter, student } = raw.data;
  const scope = { schoolId: school.id, yearId: year, classId, date };
  const rights = await academicView(attendanceCorrectionCapabilities(token, scope).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 400) notFound();
    throw error;
  }));
  const mayRequest = rights.canRequest && school.permissions.includes(CORRECTIONS_REQUEST);
  const mayDecide = rights.canDecide && school.permissions.includes(CORRECTIONS_DECIDE);
  if ((!mayRequest && !mayDecide) || (!mayRequest && (student || markAfter))) notFound();
  // Only degrade known temporary reads individually so an authorization
  // denial from the other read still reaches the normal access handler.
  const [corrections, marks] = await academicView(Promise.all([
    attendanceCorrections(token, scope, after).catch(recoverCorrectionRead),
    mayRequest ? attendanceCorrectionSourceMarks(token, scope, markAfter).catch(recoverCorrectionRead) : [],
  ]));
  const workspace = '/workspace/' + school.id;
  const canReadAttendance = canAccessAttendance(school.permissions);
  const attendanceUrl = canReadAttendance ? workspace + '/attendance?' + new URLSearchParams({ year, class: classId, date }) : workspace;
  const caption = [rights.yearLabel, rights.classLabel, rights.section ? 'Section ' + rights.section : '', date].filter(Boolean).join(' · ');
  const back = <p><a className="button secondary" href={attendanceUrl}>{canReadAttendance ? 'Back to class attendance' : 'Back to school workspace'}</a></p>;
  if (corrections === null || marks === null) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Attendance corrections" caption={caption}>
    {back}
    <section className="panel" aria-labelledby="corrections-read-unavailable">
      <h2 id="corrections-read-unavailable">Attendance corrections could not be checked</h2>
      <p role="alert">No marks or requests are shown. Reload this date before submitting or deciding a correction.</p>
      <p><a className="button secondary" href={correctionsUrl(scope, { after, markAfter, student })}>Reload these attendance corrections</a></p>
    </section>
  </HomeworkFrame>;
  const page = corrections.slice(0, CORRECTION_PAGE);
  const source = marks.slice(0, CORRECTION_PAGE);
  // An observed newer mark permanently invalidates this request's original
  // approval precondition. Absence on this independently paged list proves nothing.
  const visibleMarkRevisions = new Map(source.map(({ studentId, revision }) => [studentId.toLowerCase(), revision]));
  const selected = student ? source.find((row) => row.studentId === student) : null;
  if (student && !selected) notFound();
  // This is only a positive observation from the authorized, visible page.
  // Pending requests on other pages or outside a requester's view still use the API guard.
  const hasVisiblePending = selected && page.some((row) => row.studentId === selected.studentId && row.state === 'PENDING');
  const lastMark = source.at(-1);
  const lastCorrection = page.at(-1);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Attendance corrections" caption={caption}>
    <p className="lead">Correction requests on <time dateTime={date}>{date}</time> are private. Only approval by a different authorized staff member changes the official mark.</p>
    {back}
    <form className="panel attendance-date" action={workspace + '/attendance/corrections'} method="get" aria-label="Choose date for correction history">
      <input type="hidden" name="year" value={year} />
      <input type="hidden" name="class" value={classId} />
      <div>
        <label htmlFor="correction-history-date">Correction history date</label>
        <input id="correction-history-date" type="date" name="date" defaultValue={date} required />
        <p className="hint">Choose another school date in {rights.yearLabel} for this same class. Changing dates starts at the first page.</p>
      </div>
      <button type="submit" className="button secondary">Show corrections for this date</button>
    </form>
    {rights.requiresApprovalForExisting && <p className="hint">This school requires independent approval for changes to existing attendance marks.</p>}
    <div className={styles.layout}>
      {mayRequest && <section className={'panel ' + styles.panel}>
        <h2>Request a correction</h2>
        {selected ? <>
          <p>{selected.studentName} · Recorded as {attendanceStatusLabels[selected.status]} · Revision {selected.revision}</p>
          <p><a className="button secondary" href={correctionsUrl(scope, { after, markAfter })}>Choose another recorded mark</a></p>
          {hasVisiblePending ? <p>A correction for this student on this date is already awaiting review.{' '}
            <a className="text-link" href="#attendance-correction-requests">See correction requests</a></p> :
            selected.revision >= Number.MAX_SAFE_INTEGER ? <p>This mark reached its revision limit and cannot be corrected.</p> :
            <RequestMarkCorrection key={selected.studentId + ':' + selected.revision} scope={scope} mark={selected} />}
        </> : <>
          <p className="hint">Choose an existing mark. A request does not change attendance.</p>
          {source.length ? <ul className="academic-list">{source.map((row) => <li key={row.studentId}>
            <div><strong>{row.studentName}</strong><p className="hint">{attendanceStatusLabels[row.status]} · Revision {row.revision}</p></div>
            <a className="button secondary" aria-label={'Request correction for ' + row.studentName}
              href={correctionsUrl(scope, { after, markAfter, student: row.studentId })}>Request correction</a>
          </li>)}</ul> : <p>No existing attendance marks are available on this page.</p>}
          <Pages label="Recorded marks pages" first={markAfter && correctionsUrl(scope, { after })}
            next={marks.length > CORRECTION_PAGE && lastMark ? correctionsUrl(scope, { after, markAfter: lastMark.studentId }) : undefined} />
        </>}
      </section>}
      <section className={'panel ' + styles.panel} aria-labelledby="attendance-correction-requests">
        <h2 id="attendance-correction-requests">{mayDecide ? 'Correction requests in this class' : 'My correction requests'}</h2>
        {page.length ? <ul className={styles.list}>{page.map((row) => <li key={row.id} className={styles.card}>
          <p className="eyebrow">{states[row.state]}</p><h3>{row.studentName}</h3>
          <dl>
            <dt>Original</dt><dd>{attendanceStatusLabels[row.originalStatus]} · Revision {row.originalRevision}</dd>
            <dt>Requested</dt><dd>{attendanceStatusLabels[row.requestedStatus]}</dd>
            <dt>Reason</dt><dd>{row.reason}</dd>
            {row.decisionReason && <><dt>Decision reason</dt><dd>{row.decisionReason}</dd></>}
          </dl>
          {row.state === 'PENDING' && !row.canDecide && <p className="hint">Another authorized staff member must review this request.</p>}
          <p><a className="button secondary" aria-label={'Check saved correction for ' + row.studentName}
            href={correctionReceiptPath(scope, row.id, after)}>Check saved correction</a></p>
          <DecideMarkCorrection scope={scope} correction={row} allow={mayDecide} queueAfter={after}
            approvalUnavailable={(visibleMarkRevisions.get(row.studentId.toLowerCase()) ?? 0) > row.originalRevision} />
        </li>)}</ul> : <p>No correction requests are available on this page.</p>}
        <Pages label="Correction requests pages" first={after && correctionsUrl(scope, { markAfter, student })}
          next={corrections.length > CORRECTION_PAGE && lastCorrection ? correctionsUrl(scope, { after: lastCorrection.id, markAfter, student }) : undefined} />
      </section>
    </div>
  </HomeworkFrame>;
}
