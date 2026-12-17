import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { markDecisionLinks } from '../../../../lib/exam-mark-decision-check';
import { EXAMS_MANAGE } from '../../../../lib/exam-contracts';
import { currentExamMark, IncompleteExamMarkRead, markRoster, markSessions } from '../../../../lib/exam-mark-api';
import { adjacentMarkRosterStudents, examMarksUrl, MARK_GRANTS, MARK_PAGE, markQuery, type MarkViewQuery } from '../../../../lib/exam-mark-contracts';
import { HomeworkFrame, HomeworkPager } from '../homework/frame';
import styles from '../exams/exam.module.css';
import { ExamMarksRosterNavigation, MarkEditor } from './forms';
import { MarkPolicySetup } from './scale-picker';

export const metadata: Metadata = { title: 'Exam marks', robots: { index: false, follow: false } };
const statusLabel = { SCORED: 'Scored', ABSENT: 'Absent', EXEMPT: 'Exempt' };
const stateLabel = { DRAFT: 'Draft exam', PUBLISHED: 'Published exam', CANCELLED: 'Cancelled exam' };

async function markPageRead<T>(request: Promise<T>) {
  return academicView(request).catch((error: unknown) => {
    if (error instanceof IncompleteExamMarkRead ||
        (error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
}

function UnverifiedMarkPage({school, query, scope}:{
  school:{id:string;displayName:string}; query:MarkViewQuery; scope:'sessions'|'roster';
}) {
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="Exam marks">
    <section className={'panel ' + styles.panel} aria-label="Exam marks selection unavailable">
      <p role="alert">{scope==='sessions' ? 'Could not verify the exam sessions on this page.' : 'Could not verify the roster for this exact exam.'}</p>
      <a href={examMarksUrl(school.id, query)}>Retry this exam marks page</a>
    </section>
  </HomeworkFrame>;
}

export default async function ExamMarksPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const manager = school.permissions.includes(EXAMS_MANAGE);
  const markGrants = MARK_GRANTS.filter((grant) => school.permissions.includes(grant));
  if (!manager && !markGrants.length) notFound();
  const result = markQuery.safeParse(await searchParams);
  if (!result.success) notFound();
  const query = result.data;
  if (!manager && (query.pickScale || query.scale)) notFound();
  const records = await markPageRead(markSessions(token, school.id, query.sessionAfter));
  if (records === null) return <UnverifiedMarkPage school={school} query={query} scope="sessions" />;
  const currentSessions = records.slice(0, MARK_PAGE);
  const session = currentSessions.find(({ id }) => id === query.exam);
  if (query.exam && !session) notFound();
  const rosterAvailable = session && session.maximumPoints !== null && markGrants.length > 0;
  let roster = rosterAvailable ? await markPageRead(markRoster(token, school.id, session.id, query.after)) : [];
  if (roster === null) return <UnverifiedMarkPage school={school} query={query} scope="roster" />;
  let currentRoster = roster.slice(0, MARK_PAGE);
  let student = currentRoster.find(({ studentId }) => studentId === query.student);
  if ((query.after && !rosterAvailable) || (query.student && !student)) notFound();
  let markUnavailable = false;
  const mark = session && student ? await academicView(currentExamMark(token, school.id, session.id, student.studentId)).catch((error: unknown) => {
    if (!(error instanceof IncompleteExamMarkRead || (error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError'))) throw error;
    markUnavailable = true;
    return null;
  }) : null;
  // The exact mark read may still find a historical mark after the learner
  // leaves this class. On either a complete mark or ambiguous 404, reprove
  // this learner on the same current authorized page before showing an editor.
  if (session && student && !markUnavailable) {
    const current = await markPageRead(markRoster(token, school.id, session.id, query.after));
    if (current === null) return <UnverifiedMarkPage school={school} query={query} scope="roster" />;
    const verifiedPage = current.slice(0, MARK_PAGE);
    const verifiedStudent = verifiedPage.find(({ studentId }) => studentId === query.student);
    if (!verifiedStudent) notFound();
    // Display the same roster that confirmed current membership, including its pagination boundary.
    roster = current;
    currentRoster = verifiedPage;
    student = verifiedStudent;
  }
  const lastSession = currentSessions.at(-1);
  const lastStudent = currentRoster.at(-1);
  const hasNextRosterPage=roster.length>MARK_PAGE&&!!lastStudent;
  const base = examMarksUrl(school.id);
  const rosterQuery = { exam: session?.id, sessionAfter: query.sessionAfter };
  // Both reads project the same immutable exam policy. Do not review a conflicting mark.
  const conflictingMaximum = mark !== null && mark.maximumPoints !== session?.maximumPoints;
  // Releasing the current version requires its approval. A prior release can outlive approval of a new draft.
  const conflictingRelease = mark !== null && mark.releasedVersion === mark.version && mark.approvedVersion !== mark.version;
  const reviewIssue = markUnavailable ? 'This mark could not be checked right now.' :
    conflictingMaximum ? 'This mark could not be verified against the exam’s permanent maximum.' :
      conflictingRelease ? 'This mark’s release status could not be verified.' : null;
  const adjacent = session && student && !reviewIssue ? adjacentMarkRosterStudents(currentRoster, student.studentId) : {};
  const adjacentUrl = (selected?: string) => selected
    ? examMarksUrl(school.id, { ...rosterQuery, after: query.after, student: selected }) : undefined;
  const decisionChecks=mark&&session&&student&&!reviewIssue ? await markDecisionLinks(key(),token,
    {school:school.id,exam:session.id,student:student.studentId,after:query.after,sessionAfter:query.sessionAfter},
    markGrants,session,mark) : undefined;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="Exam marks">
    <p className="lead">Private school records. Recording a mark, approving it, and releasing it are separate actions.</p>
    {!session && <section className={'panel ' + styles.panel}>
      <h2>Select an exam</h2>
      {currentSessions.length ? <ul className="academic-list">{currentSessions.map((row) => <li key={row.id}>
        <div><strong>{row.title}</strong><p className="hint">{row.classLabel} · Section {row.section} · {row.subjectLabel} · <time dateTime={row.examOn}>{row.examOn}</time></p></div>
        <Link className="button secondary" aria-label={'Open marks for ' + row.title}
          href={examMarksUrl(school.id, { exam: row.id, sessionAfter: query.sessionAfter })} prefetch={false}>Open marks</Link>
      </li>)}</ul> : <p className="hint">No exam sessions are available in your authorized scope on this page.</p>}
      <HomeworkPager first={query.sessionAfter && base} next={records.length > MARK_PAGE && lastSession ?
        examMarksUrl(school.id, { sessionAfter: lastSession.id }) : undefined} />
    </section>}
    {session && <ExamMarksRosterNavigation className={styles.layout}>
      <p><Link className="button secondary" href={examMarksUrl(school.id, { sessionAfter: query.sessionAfter })}
        prefetch={false} data-exam-marks-roster-navigation>Choose another exam</Link></p>
      <section className={'panel ' + styles.panel}>
        <p className="eyebrow">{stateLabel[session.state]}</p><h2>{session.title}</h2>
        <p>{session.classLabel} · Section {session.section} · {session.subjectLabel} · <time dateTime={session.examOn}>{session.examOn}</time></p>
        <p>{session.maximumPoints === null ? 'No mark maximum is set.' : 'Permanent maximum: ' + session.maximumPoints + ' points.'}</p>
        {manager && session.state !== 'CANCELLED' && <MarkPolicySetup key={session.id} token={token} schoolId={school.id} exam={session} query={query} />}
        {!rosterAvailable && <p className="hint">{!markGrants.length ? 'Your account can manage exam policies but cannot read student marks.' :
          'A school exam manager must set the permanent maximum before marks can be recorded.'}</p>}
      </section>
      {rosterAvailable && <section className={'panel ' + styles.panel}>
        <h2>Students in this exam’s class</h2>
        {currentRoster.length ? <ul className="academic-list">{currentRoster.map((row) => <li key={row.studentId}>
          <strong>{row.studentName}</strong>
          {row.studentId === student?.studentId ? <span>Selected</span> : <Link className="button secondary"
            aria-label={'Review mark for ' + row.studentName} href={examMarksUrl(school.id, { ...rosterQuery, after: query.after, student: row.studentId })}
            prefetch={false} data-exam-marks-roster-navigation>View mark</Link>}
        </li>)}</ul> : <p className="hint">No students are available for this exam on this page.</p>}
        {(query.after||hasNextRosterPage)&&<nav className="pagination" aria-label="Exam marks roster pages">
          {query.after&&<Link className="button secondary" href={examMarksUrl(school.id,rosterQuery)}
            prefetch={false} data-exam-marks-roster-navigation>First page</Link>}
          {hasNextRosterPage&&lastStudent&&<Link className="button secondary"
            href={examMarksUrl(school.id,{...rosterQuery,after:lastStudent.studentId})}
            prefetch={false} data-exam-marks-roster-navigation>Next page <span aria-hidden="true">→</span></Link>}
        </nav>}
      </section>}
      {student && <section className={'panel ' + styles.panel} aria-labelledby="selected-exam-mark">
        <h2 id="selected-exam-mark">{student.studentName}’s mark</h2>
        {reviewIssue ? <p role="alert">{reviewIssue}{' '}
          {markUnavailable
            ? <a href={examMarksUrl(school.id, {...rosterQuery, after: query.after, student: student.studentId})}>Reload this exact mark</a>
            : <Link prefetch={false} href={examMarksUrl(school.id, {...rosterQuery, after: query.after, student: student.studentId})}>Reload this exact mark</Link>}
        </p> : <>
          {mark ? <>
            <p><strong>Current version {mark.version}:</strong> {statusLabel[mark.status]}
              {mark.points !== null && <> · {mark.points} / {mark.maximumPoints} points</>}</p>
            <p>{mark.approvedVersion === mark.version ? 'The current version is approved.' : 'The current version is not approved.'}</p>
            <p>{mark.releasedVersion === null ? 'No version is released.' : mark.releasedVersion === mark.version ?
              'The current version is released.' : 'Version ' + mark.releasedVersion + ' remains released. The current version is private.'}</p>
            {mark.releasedVersion !== null && session.state !== 'PUBLISHED' &&
              <p className="hint">Released marks are not visible in linked portals while this exam is unpublished or cancelled.</p>}
          </> : <p>No mark recorded for this student.</p>}
          <MarkEditor key={session.id + ':' + student.studentId} schoolId={school.id} exam={session}
            studentId={student.studentId} permissions={markGrants} value={mark} decisionChecks={decisionChecks}
            adjacent={{ previous: adjacentUrl(adjacent.previous), next: adjacentUrl(adjacent.next) }} />
        </>}
      </section>}
    </ExamMarksRosterNavigation>}
  </HomeworkFrame>;
}
