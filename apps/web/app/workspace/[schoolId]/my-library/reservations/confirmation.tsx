'use client';

import { useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { applyMemberLibraryReservation, type LibraryReserveOutcome } from './actions';
import styles from './reservations.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function LibraryReservationConfirmation({ school, selection, cancel }: { school: string; selection: string; cancel: boolean }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [pending, start] = useTransition();
  const [checked, check] = useState(false);
  const [outcome, reply] = useState<LibraryReserveOutcome>();
  const busy = useRef(false);
  return <form onSubmit={(event) => {
    event.preventDefault();
    if (!ready || !checked || busy.current || (outcome && outcome.kind !== 'error')) return;
    busy.current = true;
    start(async () => {
      try { reply(await applyMemberLibraryReservation({ school, selection, confirmed:true })); }
      catch { reply(cancel ? { kind:'denied', message:'We could not verify the cancellation. Check the current status first.' }
        : { kind:'error', message:'We could not verify the reservation. Retry this same review, not a duplicate.' }); }
      finally { busy.current = false; }
    });
  }}>
    {(!outcome || outcome.kind === 'error') && <fieldset disabled={!ready || pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={checked} onChange={(event) => check(event.target.checked)} />{' '}
        {cancel ? 'I confirm cancelling this exact reservation.' : 'I confirm reserving this exact edition.'}</label>
      <p className={styles.actions}><button className="button" type="submit" disabled={!checked}>
        {pending ? 'Updating…' : outcome ? 'Retry same reservation' : cancel ? 'Confirm cancellation' : 'Confirm reservation'}
      </button></p>
    </fieldset>}
    {outcome && <p role={outcome.kind === 'saved' ? 'status' : 'alert'} className={outcome.kind === 'saved' ? 'success' : 'alert'}>
      {outcome.message}{outcome.kind === 'saved' && <> <a href={outcome.url}>View my reservations</a></>}
    </p>}
  </form>;
}
