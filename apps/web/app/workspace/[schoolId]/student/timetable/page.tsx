import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { learnerDayPagePath, learnerDaySelection } from '../../../../../lib/learner-day-timetable';
import { proveOwnTimetableLearner, readLearnerDay } from '../../../../../lib/learner-day-timetable-api';
import { personalCalendarUrl } from '../../../../../lib/my-calendar-contracts';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';

export const metadata: Metadata = { title: 'My regular periods by date', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

function checked<T>(load: Promise<T>) {
  return academicView(load.catch((error: unknown) => {
    if (error instanceof ApiError && (error.status === 429 || (error.status >= 500 && error.status < 600))) return null;
    if (error instanceof TypeError || (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  }));
}

export default async function LearnerDayPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const selection = learnerDaySelection(await searchParams);
  if (selection.kind === 'invalid') notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const base = learnerDayPagePath(school.id);
  const initial = await checked(proveOwnTimetableLearner(token, school.id));
  const date = selection.kind === 'selected' ? selection.date : undefined;
  let result = initial && date ? await checked(readLearnerDay(token, school.id, date)) : null;
  if (result?.kind === 'verified') {
    // This uncached, same-token API proof is taken after the body was verified.
    // The native date endpoint proves the actual learner/placement identity; the
    // display-name-only profile provides no new identity or placement authority.
    const fresh = await checked(proveOwnTimetableLearner(token, school.id));
    if (!fresh || fresh.displayName !== initial?.displayName) result = null;
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student portal" title="My regular periods by date">
    <RevalidatePrivatePage />
    <p><a className="text-link" href={'/workspace/' + school.id + '/student'}>Back to student workspace</a></p>
    <p className="lead">This checks your recorded weekly pattern for one date in the school’s local time. It does not confirm publication, closures, substitutions, exams, attendance, or what actually took place.</p>
    {!initial ? <section className="panel" aria-labelledby="learner-timetable-access">
      <h2 id="learner-timetable-access">Student access temporarily unavailable</h2>
      <p role="status">Student access could not be verified. No periods are shown.</p>
      <p><a className="button secondary" href={learnerDayPagePath(school.id, date)}>Check student access again</a></p>
    </section> : <section className="panel" aria-labelledby="learner-timetable-date">
      <h2 id="learner-timetable-date">Choose a school-local date</h2>
      <p><a className="button secondary" href={base+'/today'}>Check recorded periods for school today</a></p>
      <form method="get" action={base} aria-label="Choose one date">
        <label>School-local date <input name="on" type="date" required min="1900-01-01" max="9999-12-31" defaultValue={date} /></label>
        {' '}<button className="button" type="submit">Check recorded periods</button>
      </form>
    </section>}
    {initial && date && <section className="panel" aria-labelledby="learner-timetable-results">
      <h2 id="learner-timetable-results">Recorded regular periods</h2>
      <p className="hint">Selected school-local date: <time dateTime={date}>{date}</time></p>
      {result?.kind === 'verified' ? (result.regularPeriods.length
        ? <ul className="academic-list">{result.regularPeriods.map(({ id, subjectCode, subjectLabel, startsAt, endsAt }) => <li key={id}>
            <strong>{subjectLabel} ({subjectCode})</strong>
            <span><time dateTime={startsAt}>{startsAt}</time> to <time dateTime={endsAt}>{endsAt}</time></span>
          </li>)}</ul>
        : <p>No regular periods are recorded for this date.</p>)
        : <p role="status">Recorded regular periods could not be verified for this date. No periods are shown.</p>}
      {result?.kind === 'verified' &&
        <p><a className="button secondary" href={personalCalendarUrl(school.id, { from: date, to: date })}>
          Check published school calendar for this date
        </a></p>}
      {(!result || result.kind === 'unverified') &&
        <p><a className="button secondary" href={learnerDayPagePath(school.id, date)}>Check this date again</a></p>}
    </section>}
  </HomeworkFrame>;
}
