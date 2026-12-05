'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition, type FormEvent } from 'react';
import { facilityTimeText, shiftFacilityDay } from '../../../../lib/facility-time';
import { type OwnUpcomingResult } from '../../../../lib/facility-own-upcoming';
import { checkOwnUpcomingReservations } from './own-upcoming-action';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function OwnUpcomingReservations({ school, selection, exact, schoolToday, timezone }: {
  school: string; selection: string; exact?: { category: string; facility: string }; schoolToday: string; timezone: string;
}) {
  const [result, setResult] = useState<OwnUpcomingResult>();
  const [pending, start] = useTransition();
  const busy = useRef(false);
  const epoch = useRef(0);
  const hydrated = useSyncExternalStore(subscribe, client, server);
  useEffect(() => {
    const clear = () => { ++epoch.current; setResult(undefined); };
    window.addEventListener('pagehide', clear);
    return () => { ++epoch.current; window.removeEventListener('pagehide', clear); };
  }, []);
  function check(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!hydrated || busy.current) return;
    const data = new FormData(event.currentTarget);
    const read = (name: string) => String(data.get(name) ?? '').trim();
    const selected = { school, selection, category:exact?.category ?? read('category').toLowerCase(),
      facility:exact?.facility ?? read('facility').toLowerCase(), from:read('from'), to:read('to') };
    busy.current = true;
    const selectedEpoch = ++epoch.current;
    setResult(undefined);
    start(async () => {
      try {
        const verified = await checkOwnUpcomingReservations(selected);
        if (epoch.current === selectedEpoch) setResult(verified);
      } catch {
        if (epoch.current === selectedEpoch) setResult({kind:'unavailable'});
      } finally { busy.current = false; }
    });
  }
  const max = shiftFacilityDay(schoolToday, 90);
  return <section className="panel" aria-labelledby="own-upcoming-facility-heading">
    <h2 id="own-upcoming-facility-heading">My upcoming reservations for this facility</h2>
    <p>Choose up to 31 school-local days in {timezone}. Only your bookings that start in this window and were still
      upcoming when checked can appear. This does not show room availability or make or cancel a booking.</p>
    <form method="post" aria-label="Check my upcoming facility reservations" onSubmit={check}
      onChange={() => { ++epoch.current; setResult(undefined); }}>
      <fieldset disabled={!hydrated || pending}>
        <legend>Exact facility and school-local dates</legend>
        {exact ? <dl><dt>Category ID</dt><dd><code>{exact.category}</code></dd><dt>Room ID</dt><dd><code>{exact.facility}</code></dd></dl>
          : <><p><label>Category ID <input name="category" required minLength={36} maxLength={36} autoComplete="off" /></label></p>
            <p><label>Room ID <input name="facility" required minLength={36} maxLength={36} autoComplete="off" /></label></p></>}
        <p><label>From date <input type="date" name="from" min={schoolToday} max={max} required /></label></p>
        <p><label>Through date <input type="date" name="to" min={schoolToday} max={max} required /></label></p>
        <button type="submit" className="button">{pending ? 'Checking…' : 'Check my upcoming reservations'}</button>
      </fieldset>
    </form>
    {result?.kind === 'overflow' && <p role="alert">The complete result could not fit in this check. Choose a shorter
      date range and check again. No partial list is shown.</p>}
    {result?.kind === 'unavailable' && <p role="alert">Your upcoming reservations could not be verified. Check the
      references and dates, then try again. If the page has been open a while, reopen the booking page.
      This does not establish that you have no bookings.</p>}
    {result?.kind === 'verified' && <div role="status">
      <p>Checked {result.from} through {result.to} in {result.timezone}.</p>
      {result.reservations.length === 0 ? <p>No upcoming bookings of yours start in this room during those dates.</p>
        : <ol>{result.reservations.map(row => <li key={row.id}><dl>
          <dt>Reservation ID</dt><dd><code>{row.id}</code></dd>
          <dt>Starts</dt><dd><time dateTime={row.startsAt}>{facilityTimeText(row.startsAt, row.timezone)}</time></dd>
          <dt>Ends</dt><dd><time dateTime={row.endsAt}>{facilityTimeText(row.endsAt, row.timezone)}</time></dd>
        </dl></li>)}</ol>}
    </div>}
  </section>;
}
