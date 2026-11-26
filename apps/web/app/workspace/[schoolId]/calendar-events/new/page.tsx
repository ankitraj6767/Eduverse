import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { calendarEvents } from '../../../../../lib/calendar-event-api';
import { CALENDAR_MANAGE, calendarEventUrl, defaultCalendarWindow } from '../../../../../lib/calendar-event-contracts';
import { calendarEventPicker } from '../../../../../lib/calendar-event-picker';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../calendar.module.css';
import { CalendarDraftForm } from './form';

export const metadata: Metadata = { title: 'New calendar draft', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

export default async function NewCalendarDraft({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ year?: string | string[] }>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (!school.permissions.includes(CALENDAR_MANAGE)) notFound();
  const { year: rawYear } = await searchParams;
  const parsed = rawYear === undefined ? undefined : schoolIdSchema.safeParse(rawYear);
  if (parsed?.success === false) notFound();
  await academicView(calendarEvents(token, school.id, defaultCalendarWindow(Date.now()), 1));
  const { schoolWide, years, classes } = await academicView(calendarEventPicker(token, school.id, school.permissions, parsed?.data));
  const year = years.find(({ id }) => id === parsed?.data);
  if (parsed && !year) notFound();
  const base = calendarEventUrl(school.id);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Create a calendar draft">
    <p className="lead">Save an event or closure as a private draft. Publication is a separate action.</p>
    <p><Link className="text-link" href={base} prefetch={false}>Back to calendar events</Link></p>
    {!schoolWide && <p className="hint">Your available audiences are limited to classes assigned to your account.</p>}
    {year ? <>
      <p><Link className="text-link" href={base + '/new'} prefetch={false}>Choose another academic year</Link></p>
      {schoolWide || classes.length ? <CalendarDraftForm key={year.id} schoolId={school.id} year={year} classes={classes} schoolWide={schoolWide} />
        : <section className="panel"><h2>No assigned class in this year</h2></section>}
    </> : <section className={'panel ' + styles.panel} aria-labelledby="calendar-year-heading">
      <h2 id="calendar-year-heading">Choose the academic year</h2>
      {years.length ? <ul className={styles.list}>{years.map((item) => <li className={styles.item} key={item.id}>
        <strong>{item.label}</strong>
        <Link className="text-link" href={base + '/new?' + new URLSearchParams({ year: item.id })} prefetch={false}
          aria-label={'Choose calendar year ' + item.label}>Choose this year</Link>
      </li>)}</ul> : <p className="hint">No authorized academic years are available.</p>}
    </section>}
  </HomeworkFrame>;
}
