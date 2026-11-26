'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { StaffExam } from '../../../../lib/exam-contracts';
import { updateExamState, type ExamActionState } from './actions';
import styles from './exam.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const options = [{ value: 'PUBLISHED', label: 'Publish to linked calendars' },
  { value: 'DRAFT', label: 'Return to draft' }, { value: 'CANCELLED', label: 'Cancel permanently' }] as const;

export function ExamStateForm({ schoolId, row }: {
  schoolId: string; row: Pick<StaffExam, 'id' | 'title' | 'state' | 'revision'>;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [mode, selectMode] = useState('');
  const [state, dispatch, pending] = useActionState<ExamActionState, FormData>(async (_prev, data) => {
    const result = await updateExamState(schoolId, row.id, data);
    if (result.kind === 'success') selectMode('');
    return result;
  }, { kind: 'idle' });
  const blocked = !ready || pending || state.kind === 'conflict';
  const limited = row.revision >= Number.MAX_SAFE_INTEGER;
  return <div className={styles.state}>
    {row.state === 'CANCELLED' ? <p className="hint">Cancelled sessions cannot be restored.</p> : limited ?
      <p className="hint">This exam reached its revision limit and cannot be changed.</p> :
      <form key={row.revision} action={dispatch} className={styles.form} aria-label={'Change exam state for ' + row.title}
        onReset={(event) => event.preventDefault()}>
        <input type="hidden" name="expectedRevision" value={row.revision} />
        <label>Calendar action<select name="state" required value={mode} onChange={(event) => selectMode(event.target.value)} disabled={blocked}>
          <option value="">Choose an action</option>
          {options.filter(({ value }) => value !== row.state).map(({ value, label }) => <option key={value} value={value}>{label}</option>)}
        </select></label>
        {mode && <label key={mode} className="role-checkbox"><input type="checkbox" required name="confirm" disabled={blocked} />
          {mode === 'CANCELLED' ? 'I confirm permanent cancellation. The session cannot be restored.' : mode === 'PUBLISHED' ?
            'I confirm showing this exam to linked students and families.' : 'I confirm removing this exam from linked calendars.'}
        </label>}
        <div className={styles.actions}><button className="button secondary" disabled={blocked || !mode}>
          {pending ? 'Saving…' : 'Save calendar change'}</button></div>
      </form>}
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload exam calendar</button>}
  </div>;
}
