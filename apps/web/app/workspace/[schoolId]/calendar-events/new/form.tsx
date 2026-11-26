'use client';

import Link from 'next/link';
import { useActionState, useState, useSyncExternalStore } from 'react';
import { calendarEventUrl } from '../../../../../lib/calendar-event-contracts';
import { createEvent, type CalendarSaveState } from '../actions';
import styles from '../calendar.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;

export function CalendarDraftForm({ schoolId, year, classes, schoolWide }: {
  schoolId: string;
  year: { id: string; label: string; startsOn: string; endsOn: string };
  classes: { id: string; label: string; section: string }[];
  schoolWide: boolean;
}) {
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [title, setTitle] = useState('');
  const [kind, setKind] = useState('EVENT');
  const [audience, setAudience] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [state, dispatch, pending] = useActionState<CalendarSaveState, FormData>(
    (_previous, form) => createEvent(schoolId, year.id, form), { kind: 'idle' });
  const locked = !hydrated || pending || !!state.created;

  return <form className={'panel ' + styles.form} action={dispatch} onReset={(e) => e.preventDefault()} aria-label="New calendar draft">
    <p className="hint">Academic year: {year.label}. Dates must remain inside this academic year.</p>
    <fieldset className={styles.fields} disabled={locked}>
      <label>Event title<input name="title" required maxLength={120} value={title} onChange={(e) => setTitle(e.target.value)} /></label>
      <label>Kind<select name="kind" value={kind} onChange={(e) => setKind(e.target.value)}>
        <option value="EVENT">Event</option><option value="CLOSURE">Closure</option>
      </select></label>
      <label>Audience<select name="audience" required value={audience} onChange={(e) => setAudience(e.target.value)}>
        <option value="">Select an audience</option>
        {schoolWide && <option value="school">Whole school</option>}
        {classes.map((item) => <option key={item.id} value={item.id}>{item.label} · Section {item.section}</option>)}
      </select></label>
      {kind === 'CLOSURE' && <p className="hint">This draft has no effect until published. A published closure can block attendance marking, exam creation, and exam publication for the selected audience. Existing records are unchanged.</p>}
      <div className={styles.filters}>
        <label>Starts on<input name="startsOn" type="date" value={from} required min={year.startsOn} max={year.endsOn} onChange={(e) => setFrom(e.target.value)} /></label>
        <label>Ends on<input name="endsOn" type="date" value={to} required min={from || year.startsOn} max={year.endsOn} onChange={(e) => setTo(e.target.value)} /></label>
      </div>
    </fieldset>
    <div className={styles.actions}>
      <button className="button" type="submit" disabled={locked}>{pending ? 'Saving…' : 'Save private draft'}</button>
      {state.created && <Link className="button secondary" href={calendarEventUrl(schoolId, { from: state.created.startsOn, to: state.created.endsOn })}
        prefetch={false}>View calendar for these dates</Link>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
