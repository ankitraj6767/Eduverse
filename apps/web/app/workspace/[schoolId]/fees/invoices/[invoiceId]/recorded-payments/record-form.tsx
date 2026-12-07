'use client';

import { useEffect, useRef, useState, type FormEvent } from 'react';
import { exactRecordedMinor, operationForRecording, recordedFeeMethodLabels, recordPaymentFields } from '../../../../../../../lib/recorded-fee-payment-contracts';
import { recordReceivedPayment } from './actions';

export function RecordFeeForm({ school, invoice, currency, digits }: { school: string; invoice: string; currency: string; digits: number }) {
  const key = 'eduverse-offline-fee-operation:' + school + ':' + invoice;
  const [storageReady, setStorageReady] = useState(false);
  const [storageError, setStorageError] = useState(false);
  const [pending, setPending] = useState(false);
  const [recovery, setRecovery] = useState(false);
  const [result, setResult] = useState<{ ok: boolean; message: string } | null>(null);
  const flight = useRef(false);
  const completed = useRef(false);

  useEffect(() => {
    try {
      setRecovery(sessionStorage.getItem(key) !== null);
      setStorageReady(true);
    } catch {
      setStorageError(true);
    }
  }, [key]);

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (flight.current || completed.current || !storageReady || result?.ok) return;
    const form = new FormData(e.currentTarget);
    const fields = recordPaymentFields.safeParse({method: form.get('method'), amount: form.get('amount'),
      receivedOn: form.get('receivedOn'), confirmed: form.get('confirmed')});
    if (!fields.success || exactRecordedMinor(fields.data.amount, digits) === undefined) {
      setResult({ok: false, message: 'Enter a positive amount using this currency’s decimal precision, a received date, and a method. Confirm the money was already received.'});
      return;
    }
    flight.current = true;
    setPending(true);
    setResult(null);
    let operation: string;
    try { operation = operationForRecording(sessionStorage, key, () => crypto.randomUUID()); }
    catch {
      setStorageError(true);
      setPending(false);
      flight.current = false;
      return;
    }
    try {
      const reply = await recordReceivedPayment(school, invoice, operation, form);
      if (reply.ok) {
        // A queued handler can still see the old render after the operation key is cleared.
        completed.current = true;
        // Do not replace it while any attempt is unconfirmed. A failed local cleanup leaves a safe replay.
        try { if (sessionStorage.getItem(key) === operation) sessionStorage.removeItem(key); } catch { }
        setRecovery(false);
      } else setRecovery(true);
      setResult(reply);
    } catch {
      setRecovery(true);
      setResult({ok: false, message: 'Recording could not be confirmed. Check the ledger and retry the same details; the original operation will be reused.'});
    } finally {
      setPending(false);
      flight.current = false;
    }
  }

  return <form method="post" onSubmit={submit} aria-label="Record money already received">
    {storageError && <p role="alert">This browser could not keep the recording reference. No new attempt was started. Check the ledger before trying again.</p>}
    {recovery && <p className="hint">An attempt for this invoice is still open in this tab. Check the ledger and use the exact original amount, method, and date to confirm an unverified attempt. Do not enter a different payment until that attempt is resolved.</p>}
    <fieldset disabled={!storageReady || storageError || pending || !!result?.ok}>
      <p><label>Amount received ({currency}) <input name="amount" type="text" required inputMode={digits ? 'decimal' : 'numeric'}
        maxLength={24} placeholder={digits ? '0.' + '0'.repeat(digits) : '0'} className="max-w-full" /></label></p>
      <p><label>Received date (school local) <input name="receivedOn" type="date" required /></label></p>
      <p><label>Received by <select name="method" defaultValue="" required>
        <option value="">Choose a method</option>
        {Object.entries(recordedFeeMethodLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select></label></p>
      <p><label><input name="confirmed" type="checkbox" value="yes" required /> I confirm this money was already received outside Eduverse.</label></p>
      <button className="button primary" type="submit">{pending ? 'Checking recording…' : 'Record received payment'}</button>
    </fieldset>
    {result && <p role={result.ok ? 'status' : 'alert'} className="break-all">{result.message}</p>}
  </form>;
}
