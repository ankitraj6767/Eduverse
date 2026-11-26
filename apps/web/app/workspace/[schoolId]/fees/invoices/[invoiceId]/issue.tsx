'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { InvoiceSummary } from '../../../../../../lib/fee-invoice-contracts';
import { issueDraft, type InvoiceState } from '../actions';
import styles from '../../fees.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function IssueDraftControl({ schoolId, summary }: { schoolId: string; summary: InvoiceSummary }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [record, setRecord] = useState(summary);
  const [state, action, pending] = useActionState<InvoiceState, FormData>(async (_previous, form) => {
    const result = await issueDraft(schoolId, record.id, form);
    if (result.saved) setRecord(result.saved);
    return result;
  }, { kind: 'idle' });
  const blocked = !ready || pending || state.kind === 'conflict';
  return <section className={'panel ' + styles.panel} aria-labelledby="invoice-issuance">
    <h2 id="invoice-issuance">Family portal visibility</h2>
    {record.state === 'DRAFT' ? <form action={action} className={styles.fields} onReset={(event) => event.preventDefault()} aria-label="Issue invoice">
      <p className="hint">This makes the invoice visible to guardians linked to the student. It won’t send notices or charge a payment.</p>
      <input type="hidden" name="expectedRevision" value={record.revision} />
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked} />I confirm this invoice can be shown in the linked family portal.</label>
      <div className={styles.buttons}>
        <button className="button" type="submit" disabled={blocked}>{pending ? 'Issuing…' : 'Issue to family portal'}</button>
        {state.kind === 'conflict' && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload invoice</button>}
      </div>
    </form> : <p className="hint">This invoice has already been issued to the family portal.</p>}
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </section>;
}
