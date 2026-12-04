'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { attendanceStatusLabels } from '../../../../../lib/attendance-contracts';
import { correctionReceiptPath, correctionUnconfirmed, type Correction, type CorrectionScope, type SourceMark } from '../../../../../lib/attendance-correction-contracts';
import { resolveCorrection, submitCorrection, type CorrectionReply } from './actions';
import styles from '../../exams/exam.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const needsReload = (state: CorrectionReply) => state.kind === 'conflict' || state.kind === 'unconfirmed';
const perform = (previous: CorrectionReply, submit: () => Promise<CorrectionReply>) =>
  needsReload(previous) ? previous : submit().catch(correctionUnconfirmed);

function Message({ state, decisionVerification }: { state: CorrectionReply; decisionVerification?: string }) {
  const message = decisionVerification
    ? 'We could not confirm whether this decision was saved. Check this exact correction without resending the decision.'
    : state.message;
  return <>
    {message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>
      {message}</p>}
    {state.receiptPath && <p><a className="button secondary" href={state.receiptPath}>Open saved correction request</a></p>}
    {decisionVerification ? <p><a className="button secondary" href={decisionVerification}>Check this exact saved correction</a></p>
      : needsReload(state) && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload current attendance</button>}
  </>;
}

export function RequestMarkCorrection({ scope, mark }: { scope: CorrectionScope; mark: SourceMark }) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<CorrectionReply, FormData>(
    (previous, input) => perform(previous, () => submitCorrection(scope, mark.studentId, mark.revision, input)), { kind: 'idle' },
  );
  const blocked = !ready || pending || needsReload(state);
  return <div className={styles.form}>
    {state.kind !== 'success' && <form className={styles.form} aria-label="Request attendance correction" action={action}
      onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (blocked) event.preventDefault(); }}>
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

export function DecideMarkCorrection({ scope, correction, allow, queueAfter, approvalUnavailable = false }: {
  scope: CorrectionScope; correction: Correction; allow: boolean; queueAfter?: string; approvalUnavailable?: boolean;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [decision, selectDecision] = useState('');
  const [state, action, pending] = useActionState<CorrectionReply, FormData>(
    (previous, input) => approvalUnavailable && input.get('decision') === 'APPROVE' ? previous :
      perform(previous, () => resolveCorrection(scope, correction.id, correction.revision, input)), { kind: 'idle' },
  );
  const blocked = !ready || pending || needsReload(state);
  const decisionAllowed = decision === 'REJECT' || (!approvalUnavailable && decision === 'APPROVE');
  return <div className={styles.form}>
    {allow && correction.canDecide && correction.state === 'PENDING' && state.kind !== 'success' &&
      <form className={styles.form + ' ' + styles.state} aria-label={'Decide correction for ' + correction.studentName}
        action={action} onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (blocked || !decisionAllowed) event.preventDefault(); }}>
        {approvalUnavailable && <p className="hint">The official attendance mark was updated after this request. Approval is unavailable. Rejecting the request leaves the current mark unchanged.</p>}
        <label>Decision<select name="decision" value={decisionAllowed ? decision : ''} onChange={(event) => selectDecision(event.target.value)} required disabled={blocked}>
          <option value="">Select a decision</option>
          {!approvalUnavailable && <option value="APPROVE">Approve and apply correction</option>}
          <option value="REJECT">Reject without changing attendance</option>
        </select></label>
        <label>Decision reason<input required name="reason" maxLength={400} disabled={blocked} /></label>
        {decisionAllowed && <label className="role-checkbox" key={decision}><input type="checkbox" name="confirm" required disabled={blocked} />
          {decision === 'APPROVE' ? 'I confirm updating this student’s official attendance mark to ' +
            attendanceStatusLabels[correction.requestedStatus] + '.' : 'I confirm rejecting the request without changing the official mark.'}
        </label>}
        <div className={styles.actions}><button className="button secondary" type="submit" disabled={blocked || !decisionAllowed}>
          {pending ? 'Saving…' : 'Save decision'}</button></div>
      </form>}
    <Message state={state} decisionVerification={allow && state.kind === 'unconfirmed'
      ? correctionReceiptPath(scope, correction.id, queueAfter) : undefined} />
  </div>;
}
