import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { key } from '../../../../../lib/auth';
import { calendarAudience } from '../../../../../lib/calendar-event-contracts';
import { openTermCalendarNext, termCalendarBasis, termCalendarNext, termCalendarPage } from '../../../../../lib/term-calendar-api';
import { canReadTermCalendar, termCalendarPath, termCalendarQuery, termCalendarWindow } from '../../../../../lib/term-calendar-contracts';
import { HomeworkFrame } from '../../homework/frame';

export const metadata: Metadata = { title: 'Academic term calendar', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';
const status = { DRAFT: 'Draft', PUBLISHED: 'Published', CANCELLED: 'Cancelled' };

export default async function TermCalendar({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const selected = termCalendarQuery.safeParse(await searchParams);
  if (!selected.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!canReadTermCalendar(school.permissions)) notFound();
  const { year: yearId, term: termId, window: index = 0, page } = selected.data;
  const basis = await academicView(termCalendarBasis(token, school.id, yearId, termId));
  if (!basis) notFound();
  const { year, term } = basis;
  const window = termCalendarWindow(year, term, index);
  if (!window) notFound();

  const scope = { school: school.id, year: year.id, term: term.id, from: window.from, to: window.to };
  const after = page ? await openTermCalendarNext(key(), token, scope, page) : undefined;
  if (after === null) notFound();
  const records = await academicView(termCalendarPage(token, scope, after));
  const next = records.nextAfter ? await termCalendarNext(key(), token, scope, records.nextAfter) : undefined;
  const href = (windowIndex: number, nextPage?: string) => termCalendarPath(school.id, year.id, term.id, windowIndex, nextPage);
  const curriculum = '/workspace/' + school.id + '/curriculum?' + new URLSearchParams({ year: year.id });

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={year.label} title="Academic term calendar">
    <p><Link className="text-link" prefetch={false} href={curriculum}>Back to terms and subjects</Link></p>
    <section className="panel" aria-labelledby="term-calendar-heading">
      <h2 id="term-calendar-heading">{term.label}</h2>
      <p>School-local dates: <time dateTime={window.from}>{window.from}</time> to <time dateTime={window.to}>{window.to}</time>, inclusive.</p>
      <p className="hint">Shows events and closures recorded in {year.label} that overlap these dates. Calendar records are not assigned to individual terms.</p>
      {(window.previous || window.next) && <nav className="workspace-tools" aria-label="Term calendar date windows">
        {window.previous && <Link className="button secondary" prefetch={false} href={href(index - 1)}>Previous date window</Link>}
        {window.next && <Link className="button secondary" prefetch={false} href={href(index + 1)}>Next date window</Link>}
      </nav>}
      {records.events.length ? <ul className="academic-list">{records.events.map((event) => <li key={event.id}>
        <div><strong>{event.title}</strong><p>{event.kind === 'CLOSURE' ? 'Closure' : 'Event'} · {calendarAudience(event)} · {status[event.state]}</p>
          <p><time dateTime={event.startsOn}>{event.startsOn}</time>
            {event.startsOn !== event.endsOn && <> to <time dateTime={event.endsOn}>{event.endsOn}</time></>}</p></div>
      </li>)}</ul> : <p className="hint">{next ? 'No matching records on this page. Check the next page for more records.'
        : page ? 'No matching records on this page.' : 'No calendar records for this academic year overlap these dates.'}</p>}
      {(page || next) && <nav className="workspace-tools" aria-label="Term calendar record pages">
        {page && <Link className="button secondary" prefetch={false} href={href(index)}>First page in this window</Link>}
        {next && <Link className="button secondary" prefetch={false} href={href(index, next)}>Next record page</Link>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
