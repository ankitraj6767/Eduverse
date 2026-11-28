import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { readSchoolAudit } from '../../../../lib/school-audit-api';
import {
  AUDIT_EVENTS_READ, AUDIT_EVENT_PAGE, auditPrefixes, auditTimeLabel, auditWindowParams, auditWindowPresets, auditWindowSchema, defaultAuditBounds,
} from '../../../../lib/school-audit-contracts';
import { HomeworkFrame } from '../homework/frame';
import styles from '../homework/homework.module.css';

export const metadata: Metadata = {title: 'School audit timeline', robots: {index: false, follow: false}};
export const dynamic = 'force-dynamic';

export default async function SchoolAuditTimeline({params, searchParams}: {
  params: Promise<{schoolId: string}>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const {school, token} = await signedSchool((await params).schoolId);
  if (!school.permissions.includes(AUDIT_EVENTS_READ)) notFound();
  const now = new Date();
  const defaults = defaultAuditBounds(now);
  const query = await searchParams;
  const presets = auditWindowPresets(now, query.prefix);
  const submitted = Object.keys(query).length > 0;
  const window = auditWindowSchema.safeParse(query);
  const result = window.success ? await academicView(readSchoolAudit(token, school.id, window.data)) : undefined;
  const rows = result?.slice(0, AUDIT_EVENT_PAGE);
  const next = rows?.at(-1)?.cursor;
  const base = '/workspace/' + school.id + '/audit-events';

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School administration" title="School audit timeline">
    <p className="lead">A minimal, read-only view of recorded school actions. It does not show people, records or other identifiers. It is not a complete activity history or proof that records are tamper-evident.</p>
    <section className={'panel ' + styles.panel} aria-labelledby="audit-window">
      <h2 id="audit-window">Time window</h2>
      <p className="hint" id="audit-bound-help">For a custom range, enter an ISO timestamp with Z (UTC) or an explicit offset, such as 2026-11-26T14:00:00+05:30. The first moment is included, the last is excluded, and the window cannot exceed 31 days.</p>
      <p className="hint" id="audit-window-presets-help">Quick ranges use UTC and start at the first page. They keep the current action category if valid.</p>
      <nav aria-label="Quick audit time windows" aria-describedby="audit-window-presets-help" className="pagination">
        {presets.map(({label, window: preset}) => <Link key={label} className="button secondary" prefetch={false}
          href={base + '?' + auditWindowParams(preset)}>{label}</Link>)}
      </nav>
      <form className={styles.form} action={base} method="get" aria-label="Filter school audit events">
        <label>From (inclusive)<input name="from" type="text" required maxLength={25} autoComplete="off" spellCheck={false}
          defaultValue={typeof query.from === 'string' && query.from.length <= 25 ? query.from : defaults.from} aria-describedby="audit-bound-help" /></label>
        <label>To (exclusive)<input name="to" type="text" required maxLength={25} autoComplete="off" spellCheck={false}
          defaultValue={typeof query.to === 'string' && query.to.length <= 25 ? query.to : defaults.to} aria-describedby="audit-bound-help" /></label>
        <label>Action category<select name="prefix" defaultValue={window.success ? window.data.prefix ?? '' : ''}>
          <option value="">All action categories</option>
          {auditPrefixes.map(({value, label}) => <option key={value} value={value}>{label}</option>)}
        </select></label>
        <div><button className="button primary" type="submit">Apply filters</button></div>
      </form>
      {!submitted && <p className="hint">Apply a time window to view this school’s events.</p>}
      {submitted && !window.success && <p className="alert" role="alert">Choose a known action category and two valid timestamps with explicit offsets, in order and no more than 31 days apart.</p>}
      {result === null && <p className="alert" role="alert">This filter or page is unavailable. Apply the filters again to restart at the first page.</p>}
    </section>
    {rows && window.success && <section className={'panel attendance-roster ' + styles.panel} aria-labelledby="audit-list">
      <h2 id="audit-list">Recorded events</h2>
      {rows.length ? <ol className={styles.items}>{rows.map((entry) => <li className={styles.item} key={entry.cursor}>
        <h3><code>{entry.action}</code></h3>
        <p><time dateTime={entry.occurredAt}>{auditTimeLabel(entry.occurredAt)}</time></p>
      </li>)}</ol> : <p className="hint">No recorded events match this time window and category.</p>}
      {(window.data.after || (next && result!.length > AUDIT_EVENT_PAGE)) &&
        <nav aria-label="Audit timeline pages" className="pagination">
          {window.data.after && <Link className="button secondary" prefetch={false}
            href={base + '?' + auditWindowParams({...window.data, after: undefined})}>First page</Link>}
          {next && result!.length > AUDIT_EVENT_PAGE && <Link className="button secondary" prefetch={false}
            href={base + '?' + auditWindowParams({...window.data, after: next})}>Next page</Link>}
        </nav>}
    </section>}
  </HomeworkFrame>;
}
