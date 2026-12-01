'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { confirmMemberConference, type ConferenceOutcome } from './actions';

const subscribe = () => () => {};
const alive = () => true;
const ssr = () => false;

export function ConferenceReviewForm({ school, selection, operation }: { school: string; selection: string; operation: 'book' | 'cancel' }) {
  const hydrated = useSyncExternalStore(subscribe, alive, ssr);
  const [confirmed, setConfirmed] = useState(false);
  const [pending, start] = useTransition();
  const [outcome, setOutcome] = useState<ConferenceOutcome>();
  const submitted = useRef(false);
  // Pending is a rendered snapshot. Hold the synchronous guard until a
  // retryable outcome commits; successful and denied reviews stay consumed.
  useEffect(() => {
    if (!pending && outcome?.kind === 'error') submitted.current = false;
  }, [outcome, pending]);
  const book = operation === 'book';
  return <form aria-label={book ? 'Confirm conference reservation' : 'Confirm conference cancellation'} onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || !confirmed || pending || submitted.current || outcome?.kind === 'success' || outcome?.kind === 'denied') return;
    submitted.current = true;
    setOutcome(undefined);
    start(async () => {
      try { setOutcome(await confirmMemberConference({ school, selection, confirmed })); }
      catch { setOutcome({ kind: 'error', message: 'We could not confirm the change. Retry this same review or check your reservations.' }); }
    });
  }}>
    {outcome?.kind !== 'success' && outcome?.kind !== 'denied' && <fieldset disabled={!hydrated || pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />
        {' '}{book ? 'I confirm this child and conference time.' : 'I confirm cancellation of this exact reservation.'}</label>
      <p><button className="button" type="submit" disabled={!confirmed}>{pending ? 'Confirming…' : book ? 'Confirm reservation' : 'Confirm cancellation'}</button></p>
    </fieldset>}
    {outcome && <p className={outcome.kind === 'success' ? 'success' : 'alert'} role={outcome.kind === 'success' ? 'status' : 'alert'}>{outcome.message}</p>}
  </form>;
}
