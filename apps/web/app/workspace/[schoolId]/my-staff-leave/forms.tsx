'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { staffLeaveDayCount, staffLeaveMaximumEnd } from '../../../../lib/my-staff-leave-contracts';
import { confirmMyStaffLeave, prepareMyStaffLeave, type StaffLeaveOutcome, type StaffLeavePrepared } from './actions';
import styles from './staff-leave.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const unverified = { kind: 'error', message: 'We could not verify the result. Retry this same review or check your leave requests. Do not submit a duplicate.' } as const;

const withdrawalUnverified = {
  kind: 'uncertain', message: 'We could not verify the withdrawal. Check the current request without resending.',
} as const;

function Confirmation({ school, selection, readbackUrl, onEdit }: {
  school: string; selection: string; readbackUrl?: string; onEdit?: () => void;
}) {
  const withdrawal = readbackUrl !== undefined;
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [confirmed, setConfirmed] = useState(false);
  const [outcome, setOutcome] = useState<StaffLeaveOutcome>();
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  const withdrawalTerminal = useRef(false);
  return <form onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || !confirmed || inFlight.current || withdrawalTerminal.current || (outcome && outcome.kind !== 'error')) return;
    inFlight.current = true;
    start(async () => {
      try {
        const result = await confirmMyStaffLeave({ school, selection, confirmed: true });
        if (withdrawal && result.kind !== 'error') withdrawalTerminal.current = true;
        setOutcome(result);
      } catch {
        if (withdrawal) withdrawalTerminal.current = true;
        setOutcome(withdrawal ? withdrawalUnverified : unverified);
      }
      finally { inFlight.current = false; }
    });
  }}>
    {(!outcome || outcome.kind === 'error') && <fieldset disabled={!hydrated || pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />{' '}
        {withdrawal ? 'I confirm withdrawal of this pending request.' : 'I confirm this category and inclusive date range.'}</label>
      <p className={styles.actions}><button className="button" type="submit" disabled={!confirmed}>
        {pending ? 'Confirming…' : outcome?.kind === 'error' ? 'Retry same review' : withdrawal ? 'Confirm withdrawal' : 'Confirm and request leave'}
      </button>
      {!outcome && onEdit && <button type="button" className="button secondary" onClick={onEdit}>Edit dates</button>}</p>
    </fieldset>}
    {outcome && <p role={outcome.kind === 'success' ? 'status' : 'alert'} className={outcome.kind === 'success' ? 'success' : 'alert'}>
      {outcome.message}{outcome.kind === 'success' && <> <a href={outcome.url}>View leave request</a></>}
    </p>}
    {outcome?.kind === 'uncertain' && readbackUrl && <p><a className="button secondary" href={readbackUrl}>Check this exact request without resending</a></p>}
  </form>;
}
export function StaffLeaveWithdrawalForm(props: { school: string; selection: string; readbackUrl: string }) {
  return <Confirmation {...props} />;
}
export function StaffLeaveDraftForm({ school, selection, category, categoryCode, schoolToday }: {
  school: string; selection: string; category: string; categoryCode: string; schoolToday: string;
}) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [startsOn, setStart] = useState('');
  const [endsOn, setEnd] = useState('');
  const [result, setResult] = useState<StaffLeavePrepared>();
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const reviewed = result?.kind === 'ready';
  useEffect(() => { if (reviewed) heading.current?.focus(); }, [reviewed]);
  if (result?.kind === 'ready') return <section aria-labelledby="staff-leave-review">
    <h3 id="staff-leave-review" tabIndex={-1} ref={heading}>Review your leave request</h3>
    <dl><dt>Category</dt><dd>{result.category} ({result.categoryCode})</dd><dt>Start date</dt><dd><time dateTime={result.startsOn}>{result.startsOn}</time></dd>
      <dt>End date</dt><dd><time dateTime={result.endsOn}>{result.endsOn}</time></dd>
      <dt>Calendar days (inclusive)</dt><dd>{staffLeaveDayCount(result.startsOn, result.endsOn)}</dd></dl>
    <p>This records a request for school review. It does not approve leave, change a calendar or payroll, or send a notification.</p>
    <Confirmation school={school} selection={result.selection} onEdit={() => setResult(undefined)} />
  </section>;
  return <form aria-label="Prepare a leave request" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || inFlight.current || result?.kind === 'denied') return;
    inFlight.current = true;
    start(async () => {
      try { setResult(await prepareMyStaffLeave({ school, selection, startsOn, endsOn })); }
      catch { setResult({ kind: 'error', message: 'We could not prepare a review. No request was submitted. Try again.' }); }
      finally { inFlight.current = false; }
    });
  }}>
    <p>Category: <strong>{category} ({categoryCode})</strong></p>
    <p id="staff-leave-date-guide">Choose 1 to 30 consecutive calendar days, including both dates.
      School-local today: <time dateTime={schoolToday}>{schoolToday}</time>.</p>
    <fieldset disabled={!hydrated || pending || result?.kind === 'denied'}>
      <legend>Leave dates</legend>
      <p><label htmlFor="staff-leave-start">Start date</label><br />
        <input id="staff-leave-start" type="date" required min={schoolToday} max="9999-12-31" value={startsOn}
          aria-describedby="staff-leave-date-guide" onChange={(event) => setStart(event.target.value)} /></p>
      <p><label htmlFor="staff-leave-end">End date</label><br />
        <input id="staff-leave-end" type="date" required min={startsOn || schoolToday}
          max={staffLeaveMaximumEnd(startsOn) ?? '9999-12-31'} value={endsOn}
          aria-describedby="staff-leave-date-guide" onChange={(event) => setEnd(event.target.value)} /></p>
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review request'}</button>
    </fieldset>
    {result && <p role="alert" className="alert">{result.message}</p>}
  </form>;
}
