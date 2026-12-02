'use client';

import { useState, useRef, useSyncExternalStore, type FormEvent } from 'react';
import { reverseReceivedPayment, type ReversalResult } from './actions';

const subscribe = () => () => {};
export function ReverseFeeForm({ school, invoice, payment, checkUrl }: { school: string; invoice: string; payment: string; checkUrl: string }) {
  const hydrated = useSyncExternalStore(subscribe, () => true, () => false);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<ReversalResult | null>(null);
  const flight = useRef(false);
  const halted = useRef(false);
  const awaitingReview = result?.ok === false && result.review === true;
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!hydrated || flight.current || halted.current) return;
    const body = new FormData(e.currentTarget);
    flight.current = true;
    setBusy(true);
    setResult(null);
    try {
      const reply = await reverseReceivedPayment(school, invoice, payment, body);
      // Lock before React commits the result so a second queued event cannot resend.
      if (reply.ok || reply.review) halted.current = true;
      setResult(reply);
    } catch {
      halted.current = true;
      setResult({ok: false, review: true, message: 'Reversal could not be confirmed. Check this receipt’s current status before doing anything else.'});
    }
    finally { setBusy(false); flight.current = false; }
  }
  return <details className="attendance-roster">
    <summary>Reverse ledger entry</summary>
    <form method="post" onSubmit={submit} aria-label="Reverse this recorded payment">
      <p className="hint">The original receipt stays in the ledger. A reversal is not a refund.</p>
      <fieldset disabled={!hydrated || busy || !!result?.ok || awaitingReview}>
        <p><label>Reason (no personal or bank details) <input name="reason" maxLength={300} className="max-w-full" required /></label></p>
        <p><label><input name="confirmed" value="yes" type="checkbox" required /> I understand this reversal does not send a refund.</label></p>
        <button type="submit" className="button secondary">{busy ? 'Checking reversal…' : 'Confirm ledger reversal'}</button>
      </fieldset>

      {result && <p role={result.ok ? 'status' : 'alert'} className="break-all">{result.message}</p>}
      {awaitingReview && <p><a className="button secondary" href={checkUrl}>Check reversal status</a></p>}
    </form>
  </details>;
}
