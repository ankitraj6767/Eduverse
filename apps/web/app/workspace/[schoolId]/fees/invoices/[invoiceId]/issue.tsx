'use client';

import { useActionState, useSyncExternalStore } from 'react';
import type { InvoiceSummary } from '../../../../../../lib/fee-invoice-contracts';
import { issueDraft, type InvoiceState } from '../actions';
import styles from '../../fees.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

function confirmsIssue(state: InvoiceState, summary: InvoiceSummary) {
  return state.kind === 'success' && state.saved?.id === summary.id &&
    state.saved.state === 'ISSUED' && state.saved.revision === summary.revision + (summary.state === 'DRAFT' ? 1 : 0);
}

export function IssueDraftControl({ schoolId, summary }: { schoolId: string; summary: InvoiceSummary }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<InvoiceState, FormData>(async (previous, form) => {
    if (summary.state === 'ISSUED' || confirmsIssue(previous, summary) || previous.kind === 'conflict') return previous;
    return issueDraft(schoolId, summary.id, form);
  }, { kind: 'idle' });
  // The incoming server summary remains authoritative after refresh. Use an
  // exact local receipt only until the issued summary arrives.
  const confirmed = confirmsIssue(state, summary);
  const issued = summary.state === 'ISSUED' || confirmed;
  const message = confirmed || (!issued && state.kind !== 'success') ? state.message : undefined;
  const blocked = !ready || pending || state.kind === 'conflict' || issued;
  return <section className={'panel ' + styles.panel} aria-labelledby="invoice-issuance">
    <h2 id="invoice-issuance">Family portal visibility</h2>
    {!issued ? <form action={action} className={styles.fields} onReset={(event) => event.preventDefault()} aria-label="Issue invoice">
      <p className="hint">This makes the invoice visible to guardians linked to the student. It won’t send notices or charge a payment.</p>
      <input type="hidden" name="expectedRevision" value={summary.revision} />
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked} />I confirm this invoice can be shown in the linked family portal.</label>
      <div className={styles.buttons}>
        <button className="button" type="submit" disabled={blocked}>{pending ? 'Issuing…' : 'Issue to family portal'}</button>
        {state.kind === 'conflict' && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload invoice</button>}
      </div>
    </form> : <p className="hint">This invoice has already been issued to the family portal.</p>}
    {message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{message}</p>}
  </section>;
}
