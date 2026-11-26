'use client';

import { useState, useRef, useSyncExternalStore, type FormEvent } from 'react';
import { reverseReceivedPayment } from './actions';

const subscribe = () => () => {};
export function ReverseFeeForm({ school, invoice, payment }: { school: string; invoice: string; payment: string }) {
  const hydrated = useSyncExternalStore(subscribe, () => true, () => false);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<{ ok: boolean; message: string } | null>(null);
  const flight = useRef(false);
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!hydrated || flight.current || result?.ok) return;
    const body = new FormData(e.currentTarget);
    flight.current = true;
    setBusy(true);
    setResult(null);
    try { setResult(await reverseReceivedPayment(school, invoice, payment, body)); }
    catch { setResult({ok: false, message: 'Reversal could not be confirmed. Check the ledger before retrying the same reason.'}); }
    finally { setBusy(false); flight.current = false; }
  }
  return <details className="attendance-roster">
    <summary>Reverse ledger entry</summary>
    <form method="post" onSubmit={submit} aria-label="Reverse this recorded payment">
      <p className="hint">The original receipt stays in the ledger. A reversal is not a refund.</p>
      <fieldset disabled={!hydrated || busy || !!result?.ok}>
        <p><label>Reason (no personal or bank details) <input name="reason" maxLength={300} className="max-w-full" required /></label></p>
        <p><label><input name="confirmed" value="yes" type="checkbox" required /> I understand this reversal does not send a refund.</label></p>
        <button type="submit" className="button secondary">{busy ? 'Checking reversal…' : 'Confirm ledger reversal'}</button>
      </fieldset>
      {result && <p role={result.ok ? 'status' : 'alert'} className="break-all">{result.message}</p>}
    </form>
  </details>;
}
