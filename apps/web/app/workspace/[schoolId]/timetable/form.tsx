'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { schoolTimetablePath, type TimetableProposal } from '../../../../lib/timetable-preflight-contracts';
import { timetableScheduleUnconfirmed } from '../../../../lib/timetable-period-recovery';
import type { termWeekdays } from '../../../../lib/curriculum-contracts';
import { schedulePeriod, type TimetableState } from './actions';

const subscribe = () => () => {};
const serverSnapshot = () => false;
const clientSnapshot = () => true;

export function PeriodForm({ context, subjects, weekdays, proposal }: {
  proposal?:TimetableProposal;
  context: Parameters<typeof schedulePeriod>[0];
  weekdays: ReturnType<typeof termWeekdays>;
  subjects: Array<{ id: string; code: string; label: string }>;
}) {
  const ready = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [version, setVersion] = useState(0);
  const [state, action, pending] = useActionState<TimetableState, FormData>(async (previous, form) => {
    // A second click may already be queued when the first response is lost.
    if (previous.kind === 'unconfirmed') return previous;
    try {
      const result = await schedulePeriod(context, form);
      if (result.kind === 'success') setVersion((value) => value + 1);
      return result;
    } catch {
      return timetableScheduleUnconfirmed;
    }
  }, { kind: 'idle' });
  const unconfirmed = state.kind === 'unconfirmed';
  const locked = !ready || pending || unconfirmed;
  const timetable = unconfirmed ? schoolTimetablePath(context.schoolId, {
    year: context.yearId, class: context.classId, term: context.termId,
  }) : undefined;
  return <form className="panel academic-form" action={action} onReset={(event) => event.preventDefault()}
    onSubmit={(event) => { if (locked) event.preventDefault(); }} aria-label="Schedule weekly period">
    <h2>Schedule a weekly period</h2>
    {proposal&&version===0&&<p className="hint">Proposed times are filled in for review. The period is not scheduled until you submit it.</p>}
    <p className="hint">Enter start and end times in the school’s local time, not your device’s time zone.</p>
    <fieldset key={version} className="academic-fields" disabled={locked}>
      <div><label htmlFor="period-subject">Subject</label><select id="period-subject" name="subjectId" required defaultValue="">
        <option value="" disabled>Choose a subject</option>
        {subjects.map((subject) => <option key={subject.id} value={subject.id}>{subject.code} · {subject.label}</option>)}
      </select></div>
      <div><label htmlFor="period-weekday">Weekday</label><select id="period-weekday" name="weekday" required defaultValue={version===0?proposal?.weekday??'':''}
        aria-describedby={weekdays.length < 7 ? 'period-weekday-window' : undefined}>
        <option value="" disabled>Choose a day</option>
        {weekdays.map(({ label, value }) => <option key={value} value={value}>{label}</option>)}
      </select>
      {weekdays.length < 7 && <p className="hint" id="period-weekday-window">Only weekdays that occur in this term are available.</p>}</div>
      <div><label htmlFor="period-start">Start time</label><input id="period-start" name="startsAt" type="time" step={60} defaultValue={version===0?proposal?.startsAt:undefined} required /></div>
      <div><label htmlFor="period-end">End time</label><input id="period-end" name="endsAt" type="time" step={60} defaultValue={version===0?proposal?.endsAt:undefined} required /></div>
      <div><label htmlFor="period-room">Room (optional)</label><input id="period-room" name="room" maxLength={100} /></div>
      <div><label htmlFor="period-teacher">Assigned teacher ID (optional)</label>
        <input id="period-teacher" name="teacherSubject" maxLength={255} autoComplete="off" spellCheck={false} />
        <p className="hint">If provided, use the exact identity ID of a teacher already assigned to this class.</p></div>
    </fieldset>
    <button className="button" type="submit" disabled={locked}>{pending ? 'Scheduling…' : 'Schedule period'}</button>
    {state.message && <p id={unconfirmed ? 'timetable-schedule-unconfirmed' : undefined}
      role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {timetable && <p><a className="button secondary" href={timetable} aria-describedby="timetable-schedule-unconfirmed">Check this class and term timetable</a></p>}
  </form>;
}
