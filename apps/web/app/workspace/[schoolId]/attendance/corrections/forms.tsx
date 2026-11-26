'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { attendanceStatusLabels } from '../../../../../lib/attendance-contracts';
import type { Correction, CorrectionScope, SourceMark } from '../../../../../lib/attendance-correction-contracts';
import { resolveCorrection, submitCorrection, type CorrectionReply } from './actions';
import styles from '../../exams/exam.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

function Message({ state }: { state: CorrectionReply }) {
  return <>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>
      {state.message}</p>}
    {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload current attendance</button>}
  </>;
}

export function RequestMarkCorrection({ scope, mark }: { scope: CorrectionScope; mark: SourceMark }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<CorrectionReply, FormData>(
    (_previous, input) => submitCorrection(scope, mark.studentId, mark.revision, input), { kind: 'idle' },
  );
  const blocked = !ready || pending || state.kind === 'conflict';
  return <div className={styles.form}>
    {state.kind !== 'success' && <form className={styles.form} aria-label="Request attendance correction" action={action}
      onReset={(event) => event.preventDefault()}>
      <label>Proposed attendance status<select name="requestedStatus" defaultValue="" required disabled={blocked}>
        <option value="">Select a different status</option>
        {Object.entries(attendanceStatusLabels).filter(([key]) => key !== mark.status).map(([key, label]) =>
          <option value={key} key={key}>{label}</option>)}
      </select></label>
      <label>Request reason<input required name="reason" maxLength={400} disabled={blocked} aria-describedby="request-reason-help" /></label>
      <p id="request-reason-help" className="hint">Use plain text. Explain the correction without adding medical or other sensitive details.</p>
      <div className={styles.actions}><button className="button" type="submit" disabled={blocked}>{pending ? 'Submitting…' : 'Submit correction request'}</button></div>
    </form>}
    <Message state={state} />
  </div>;
}

export function DecideMarkCorrection({ scope, correction, allow }: { scope: CorrectionScope; correction: Correction; allow: boolean }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [decision, selectDecision] = useState('');
  const [state, action, pending] = useActionState<CorrectionReply, FormData>(
    (_previous, input) => resolveCorrection(scope, correction.id, correction.revision, input), { kind: 'idle' },
  );
  const blocked = !ready || pending || state.kind === 'conflict';
  return <div className={styles.form}>
    {allow && correction.canDecide && correction.state === 'PENDING' && state.kind !== 'success' &&
      <form className={styles.form + ' ' + styles.state} aria-label={'Decide correction for ' + correction.studentName}
        action={action} onReset={(event) => event.preventDefault()}>
        <label>Decision<select name="decision" value={decision} onChange={(event) => selectDecision(event.target.value)} required disabled={blocked}>
          <option value="">Select a decision</option><option value="APPROVE">Approve and apply correction</option>
          <option value="REJECT">Reject without changing attendance</option>
        </select></label>
        <label>Decision reason<input required name="reason" maxLength={400} disabled={blocked} /></label>
        {decision && <label className="role-checkbox" key={decision}><input type="checkbox" name="confirm" required disabled={blocked} />
          {decision === 'APPROVE' ? 'I confirm updating this student’s official attendance mark to ' +
            attendanceStatusLabels[correction.requestedStatus] + '.' : 'I confirm rejecting the request without changing the official mark.'}
        </label>}
        <div className={styles.actions}><button className="button secondary" type="submit" disabled={blocked || !decision}>
          {pending ? 'Saving…' : 'Save decision'}</button></div>
      </form>}
    <Message state={state} />
  </div>;
}
