'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { attendanceMarkNeedsReload, attendanceMarkUnconfirmed, attendanceStatusLabels, type AttendanceMark } from '../../../../lib/attendance-contracts';
import { saveAssignedMark, type AssignedMarkContext, type AssignedMarkState } from './actions';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;

export function AssignedMarkForm({ context, studentName, current, initialOnly = false }: {
  context: AssignedMarkContext; studentName: string; current?: AttendanceMark;
  initialOnly?: boolean;
}) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [status, setStatus] = useState<string>(current?.status ?? '');
  const [revision, setRevision] = useState(current?.revision ?? 0);
  // A fresh roster for the same class, date and learner can keep this editor
  // mounted. Its old selection is not a review of a newer recorded mark.
  const newerMark = current && current.revision > revision ? current : undefined;
  const receiptDisagrees = (result: AssignedMarkState) => !!current && !!result.saved &&
    current.revision === result.saved.revision && current.status !== result.saved.status;
  const [state, action, pending] = useActionState<AssignedMarkState, FormData>(async (previous, form) => {
    if (attendanceMarkNeedsReload(previous.kind) || newerMark || receiptDisagrees(previous)) return previous;
    let result: AssignedMarkState;
    try {
      result = await saveAssignedMark(context, form);
    } catch {
      return attendanceMarkUnconfirmed();
    }
    if (result.saved) {
      setStatus(result.saved.status);
      setRevision(result.saved.revision);
    }
    return result;
  }, { kind: 'idle' });
  const disagrees = receiptDisagrees(state);
  const needsReload = attendanceMarkNeedsReload(state.kind) || !!newerMark || disagrees;
  const olderReceipt = !!newerMark && state.kind === 'success' && !!state.saved && state.saved.revision < newerMark.revision;
  const blocked = !hydrated || pending || needsReload || (initialOnly && revision !== 0);
  return <form className="attendance-editor" action={action} onReset={(event) => event.preventDefault()}
    onSubmit={(event) => { if (blocked) event.preventDefault(); }} aria-label={'Mark attendance for ' + studentName}>
    <input type="hidden" name="expectedRevision" value={revision} />
    <div className="attendance-controls">
      <label className="sr-only" htmlFor={'assigned-mark-' + context.studentId}>Attendance status for {studentName}</label>
      <select id={'assigned-mark-' + context.studentId} value={newerMark?.status ?? (disagrees ? current?.status : status)} name="status" required disabled={blocked} onChange={(e) => setStatus(e.target.value)}>
        <option value="" disabled>Choose status</option>
        {Object.entries(attendanceStatusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select>
      <button className="button" type="submit" disabled={blocked}>{pending ? 'Saving…' : 'Save mark'}</button>
      {needsReload && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload marks</button>}
    </div>
    {state.message && !olderReceipt && !disagrees && <p role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {disagrees && !pending && <p className="alert" role="alert">
      The saved response and refreshed roster disagree. Reload marks before editing.
    </p>}
    {newerMark && !pending && <p className="hint" role="status">
      {olderReceipt ? 'Attendance saved at an earlier revision. ' : ''}A newer mark is now recorded. Reload marks before editing.
    </p>}
  </form>;
}
