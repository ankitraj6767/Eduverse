'use client';

import { useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { shiftFacilityDay } from '../../../../lib/facility-time';
import { checkProposedStart, checkProposedWindow } from './proposed-start-action';
import type { ProposedStartResult, ProposedWindowResult } from './proposed-start-review';

const subscribe = () => () => {};
const clientReady = () => true;
const serverReady = () => false;

export function ProposedStartTime({ school, selection, shownRevision, shownZone, schoolToday }: {
  school: string; selection: string; shownRevision: number; shownZone: string; schoolToday: string;
}) {
  const ready = useSyncExternalStore(subscribe, clientReady, serverReady);
  const [day, setDay] = useState('');
  const [minute, setMinute] = useState('');
  const [endMinute, setEndMinute] = useState('');
  const [result, setResult] = useState<ProposedStartResult | ProposedWindowResult>();
  const [pending, startTransition] = useTransition();
  const busy = useRef(false);
  const resultForOldInput = (result?.kind === 'checked' && (result.day !== day || result.minute !== minute || endMinute !== '')) ||
    (result?.kind === 'elapsed' && (result.day !== day || result.minute !== minute || result.endMinute !== endMinute));
  const visible = resultForOldInput ? undefined : result;
  return <section aria-labelledby="proposed-facility-start">
    <h3 id="proposed-facility-start">Check a proposed local start time</h3>
    <p>This checks how the school time zone interprets a proposed time. It does not check the calendar
      or availability, reserve this facility, or save a plan.</p>
    <p>Add an end time only if you want to check elapsed time on the same date.</p>
    <form aria-label="Check a proposed facility start time" onSubmit={(event) => {
      event.preventDefault();
      if (!ready || busy.current || !day || !minute) return;
      busy.current = true;
      setResult(undefined);
      startTransition(async () => {
        const request = { school, selection, shownRevision, shownZone, day, minute };
        try { setResult(await (endMinute ? checkProposedWindow({ ...request, endMinute }) : checkProposedStart(request))); }
        catch { setResult({ kind: 'unverified', message: 'The proposed time could not be checked. No plan was saved.' }); }
        finally { busy.current = false; }
      });
    }}>
      <fieldset disabled={!ready || pending}>
        <legend>Proposed school-local time in {shownZone}</legend>
        <label>Date <input type="date" required min={schoolToday} max={shiftFacilityDay(schoolToday, 90)}
          value={day} onChange={(event) => { setDay(event.target.value); setResult(undefined); }} /></label>
        <label>Start time <input type="time" required step={60}
          value={minute} onChange={(event) => { setMinute(event.target.value); setResult(undefined); }} /></label>
        <label>End time (optional) <input type="time" step={60}
          value={endMinute} onChange={(event) => { setEndMinute(event.target.value); setResult(undefined); }} /></label>
        <button className="button secondary" type="submit">
          {pending ? 'Checking time…' : endMinute ? 'Check elapsed time' : 'Check local time'}
        </button>
      </fieldset>
    </form>
    {visible?.kind === 'checked' ? <div role="status">
      <p>{visible.day} at {visible.minute} in {visible.timezone}.</p>
      {visible.offsets.length === 0
        ? <p>This local time does not occur on the selected date. Choose a different time.</p>
        : visible.offsets.length === 1
          ? <p>UTC offset: {visible.offsets[0]}.</p>
          : <p>This local time occurs twice: UTC{visible.offsets[0]} or UTC{visible.offsets[1]}. Specify which offset you intend.</p>}
    </div> : visible?.kind === 'elapsed' ? <p role="status">
      {visible.day}, {visible.minute} to {visible.endMinute} in {visible.timezone}: {visible.elapsedMinutes} elapsed {visible.elapsedMinutes === 1 ? 'minute' : 'minutes'}.
    </p> : visible && <p role="alert">{visible.message}</p>}
  </section>;
}
