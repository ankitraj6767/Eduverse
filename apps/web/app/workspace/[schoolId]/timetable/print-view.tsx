import type { printableTimetablePeriods } from '../../../../lib/curriculum-api';
import { WEEKDAYS } from '../../../../lib/curriculum-contracts';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { PrintClassTimetable } from './print-control';
import styles from './print-view.module.css';

type Period = Awaited<ReturnType<typeof printableTimetablePeriods>>[number];
export function ClassTimetablePrintView({ school, group, term, periods, back, retry }: {
  school: string;
  group: {yearLabel: string; label: string; section: string};
  term: {label: string; startsOn: string; endsOn: string};
  periods: Period[] | null;
  back: string; retry: string;
}) {
  return <main id="content" tabIndex={-1} className={'workspace-main '+styles.sheet}>
    <RevalidatePrivatePage />
    <header className={styles.heading}>
      <p className="eyebrow">{school}</p>
      <h1>Weekly class timetable</h1>
      <p><strong>{group.label} · Section {group.section}</strong> · {group.yearLabel}</p>
      <p>{term.label}: <time dateTime={term.startsOn}>{term.startsOn}</time> to{' '}
        <time dateTime={term.endsOn}>{term.endsOn}</time>, inclusive.</p>
      <p>Recurring scheduled periods in school-local time. Not a publication or a dated schedule; holiday and substitute changes are not included.</p>
    </header>
    <nav className={styles.controls} aria-label="Timetable print controls">
      <a className="button secondary" href={back}>Back to this timetable</a>
      {periods?.length ? <PrintClassTimetable /> : null}
    </nav>
    {periods === null ? <section className={styles.incomplete} aria-labelledby="timetable-print-unavailable">
      <h2 id="timetable-print-unavailable">Complete timetable unavailable</h2>
      <p role="alert">A complete set of periods could not be verified. No periods are shown in this preview.</p>
      <a className="button secondary" href={retry}>Check this timetable again</a>
    </section> : periods.length ?
      <div className={styles.tableScroll} tabIndex={0} role="region" aria-label="Printable weekly period table">
        <table className={styles.periods}>
          <caption>Recurring periods for {term.label} · {group.label} · Section {group.section}</caption>
          <thead><tr><th scope="col">Day</th><th scope="col">Local time</th><th scope="col">Subject</th><th scope="col">Room</th></tr></thead>
          <tbody>{periods.map(row=>
            <tr key={row.id}>
              <th scope="row">{WEEKDAYS[row.weekday-1]}</th>
              <td><time dateTime={row.startsAt}>{row.startsAt}</time> to <time dateTime={row.endsAt}>{row.endsAt}</time></td>
              <td>{row.subjectCode} · {row.subjectLabel}</td>
              <td>{row.room ?? 'Not set'}</td>
            </tr>)}</tbody>
        </table>
      </div> : <p>No weekly periods are scheduled for this exact term and class.</p>}
  </main>;
}
