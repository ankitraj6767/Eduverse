'use client';

import { useActionState, useId, useState, useSyncExternalStore } from 'react';
import { calendarEventUrl, calendarTransitions, type CalendarEvent, type CalendarStateInput, type CalendarWindow } from '../../../../lib/calendar-event-contracts';
import { changeEvent, type CalendarSaveState } from './actions';
import styles from './calendar.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;
const words = { PUBLISHED: 'Publish', DRAFT: 'Withdraw publication', CANCELLED: 'Cancel permanently' } as const;

export function CalendarStateForm({ schoolId, event, view }: { schoolId: string; event: CalendarEvent; view: CalendarWindow }) {
  const field = useId();
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [selected, setSelected] = useState<CalendarStateInput['state'] | ''>('');
  const [confirmed, setConfirmed] = useState(false);
  const [state, dispatch, pending] = useActionState<CalendarSaveState, FormData>(async (previous, form) => {
    // A queued action must not repeat an unknown or stale operation.
    if (previous.kind === 'uncertain' || previous.kind === 'conflict') return previous;
    try {
      const result = await changeEvent(schoolId, event.id, view, form);
      if (result.kind === 'success') {
        setSelected('');
        setConfirmed(false);
      }
      return result;
    } catch {
      // The Next action reply itself can be lost after the native PUT.
      return { kind: 'uncertain', message: 'Could not confirm the calendar event state. Reload this calendar page before trying again.' };
    }
  }, { kind: 'idle' });
  const options = calendarTransitions(event);
  const picked = selected && options.includes(selected) ? selected : '';
  const reload = state.kind === 'conflict' || state.kind === 'uncertain';
  const locked = !hydrated || pending || reload;

  return <form action={dispatch} onReset={(e) => e.preventDefault()} onSubmit={(e) => { if (locked) e.preventDefault(); }} className={styles.form} aria-label={'Change state for ' + event.title}>
    {options.length > 0 && <>
      <fieldset className={styles.fields} disabled={locked}>
        <input type="hidden" name="expectedRevision" value={event.revision} />
        <label htmlFor={field}>Event action</label>
        <select id={field} name="state" required value={picked} onChange={(e) => {
          setSelected(e.target.value as typeof selected);
          setConfirmed(false);
        }}>
          <option value="">Choose an action</option>
          {options.map((value) => <option key={value} value={value}>{words[value]}</option>)}
        </select>
        {picked && <label className={'role-checkbox ' + styles.check}>
          <input type="checkbox" name="confirm" required checked={confirmed} onChange={(e) => setConfirmed(e.target.checked)} />
          {picked === 'CANCELLED' ? 'I confirm permanent cancellation of this event.' :
            picked === 'DRAFT' ? 'I confirm withdrawing this event from the published calendar.' :
            event.kind === 'CLOSURE'
              ? 'I confirm publishing this closure. Attendance marking, exam creation, and exam publication for this audience and dates may be blocked.'
              : 'I confirm publishing this event for its selected audience.'}
        </label>}
      </fieldset>
      <div className={styles.actions}><button className="button secondary" type="submit" disabled={locked || !picked || !confirmed}>
        {pending ? 'Applying…' : picked ? words[picked] : 'Apply event action'}</button></div>
    </>}
    {reload && <p><a className="button secondary" href={calendarEventUrl(schoolId, view)}>Reload calendar</a></p>}
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
