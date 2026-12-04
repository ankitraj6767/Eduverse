'use client';

import { useRef, useState, useTransition, useSyncExternalStore, type FormEvent } from 'react';
import { checkOwnFacilityCancellation } from './own-cancellation-action';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function OwnCancellationCheck({ school }: { school: string }) {
  const [result, setResult] = useState<'recorded' | 'unverified'>();
  const [pending, start] = useTransition();
  const busy = useRef(false);
  const epoch = useRef(0);
  const hydrated = useSyncExternalStore(subscribe, client, server);
  function check(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!hydrated || busy.current) return;
    const data = new FormData(event.currentTarget);
    const reference = (key: string) => String(data.get(key) ?? '').trim().toLowerCase();
    const selected = { school, category: reference('category'), facility: reference('facility'), reservation: reference('reservation') };
    setResult(undefined);
    busy.current = true;
    const selectedEpoch = epoch.current;
    start(async () => {
      try {
        const verified = await checkOwnFacilityCancellation(selected);
        if (epoch.current === selectedEpoch) setResult(verified);
      } catch {
        if (epoch.current === selectedEpoch) setResult('unverified');
      }
      finally { busy.current = false; }
    });
  }
  return <details className="panel">
    <summary>Check a recorded cancellation for my reservation</summary>
    <p>Enter the exact references for a reservation you booked. This check does not send or retry a cancellation.</p>
    <form method="post" onSubmit={check} onChange={() => { ++epoch.current; setResult(undefined); }}>
      <fieldset disabled={!hydrated || pending}>
        <legend>My exact reservation</legend>
        <p><label>Category reference <input name="category" required minLength={36} maxLength={36} autoComplete="off" /></label></p>
        <p><label>Facility reference <input name="facility" required minLength={36} maxLength={36} autoComplete="off" /></label></p>
        <p><label>Reservation reference <input name="reservation" required minLength={36} maxLength={36} autoComplete="off" /></label></p>
        <button type="submit" className="button">{pending ? 'Checking…' : 'Check my exact reservation'}</button>
      </fieldset>
    </form>
    {result === 'recorded' && <p role="status">This reservation is recorded as cancelled in Eduverse.</p>}
    {result === 'unverified' && <p role="alert">A recorded cancellation could not be verified. This does not establish the reservation’s current status.</p>}
  </details>;
}
