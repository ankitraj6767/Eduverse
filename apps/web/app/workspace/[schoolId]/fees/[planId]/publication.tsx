'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { FeeSummary } from '../../../../../lib/fee-plan-contracts';
import { saveFeePublication, type FeeState } from '../actions';
import styles from '../fees.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function FeePublication({ schoolId, summary }: { schoolId: string; summary: FeeSummary }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [record, setRecord] = useState(summary);
  const [confirm, setConfirm] = useState(false);
  const [state, action, pending] = useActionState<FeeState, FormData>(async (_previous, form) => {
    const result = await saveFeePublication(schoolId, record.id, !record.published, form);
    if (result.saved) { setRecord(result.saved); setConfirm(false); }
    return result;
  }, { kind: 'idle' });
  const blocked = !ready || pending || state.kind === 'conflict';
  return <form className={'panel ' + styles.panel} action={action} aria-label="Fee plan publication" onReset={(event) => event.preventDefault()}>
    <h2>Publication</h2>
    <p><strong>{record.published ? 'Published for staff use' : 'Unpublished draft'}</strong></p>
    <input type="hidden" value={record.revision} name="expectedRevision" />
    <div className={styles.fields}>
      <label className="role-checkbox"><input name="confirm" type="checkbox" required disabled={blocked}
        checked={confirm} onChange={(event) => setConfirm(event.target.checked)} />
        {record.published ? 'I confirm this plan should be closed for staff use.' : 'I confirm this plan should be published for staff use.'}</label>
      <p className="hint">This does not send invoices, charge families or change payments.</p>
    </div>
    <div className={styles.buttons}>
      <button className="button" type="submit" disabled={blocked}>{pending ? 'Saving…' : record.published ? 'Close publication' : 'Publish fee plan'}</button>
      {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload fee plan</button>}
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
