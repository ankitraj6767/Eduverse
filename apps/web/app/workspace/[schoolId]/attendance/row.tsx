'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { attendanceMarkNeedsReload, attendanceMarkUnconfirmed, attendanceStatusLabels, type AttendanceMark } from '../../../../lib/attendance-contracts';
import { saveMark, type AttendanceContext, type MarkState } from './actions';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;

export function MarkEditor({ context, studentName, current, initialOnly = false }: {
  context: AttendanceContext; studentName: string; current?: AttendanceMark;
  initialOnly?: boolean;
}) {
  // The function action is only callable after client hydration.
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [status, setStatus] = useState<string>(current?.status ?? '');
  const [revision, setRevision] = useState(current?.revision ?? 0);
  // A refreshed roster may advance this same mounted row. Do not apply a
  // selection reviewed against the older revision to the new recorded mark.
  const newerMark = current && current.revision > revision ? current : undefined;
  const receiptDisagrees = (result: MarkState) => !!current && !!result.saved &&
    current.revision === result.saved.revision && current.status !== result.saved.status;
  const [state, action, pending] = useActionState<MarkState, FormData>(async (previous, form) => {
    if (attendanceMarkNeedsReload(previous.kind) || newerMark || receiptDisagrees(previous)) return previous;
    let result: MarkState;
    try {
      result = await saveMark(context, form);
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
      <label className="sr-only" htmlFor={'attendance-' + context.studentId}>Attendance status for {studentName}</label>
      <select id={'attendance-' + context.studentId} name="status" value={newerMark?.status ?? (disagrees ? current?.status : status)} onChange={(e) => setStatus(e.target.value)}
        required disabled={blocked}>
        <option value="" disabled>Choose status</option>
        {Object.entries(attendanceStatusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select>
      <button type="submit" className="button" disabled={blocked}>{pending ? 'Saving…' : 'Save mark'}</button>
      {needsReload && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload marks</button>}
    </div>
    {state.message && !olderReceipt && !disagrees && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
    {disagrees && !pending && <p className="alert" role="alert">
      The saved response and refreshed roster disagree. Reload marks before editing.
    </p>}
    {newerMark && !pending && <p className="hint" role="status">
      {olderReceipt ? 'Attendance saved at an earlier revision. ' : ''}A newer mark is now recorded. Reload marks before editing.
    </p>}
  </form>;
}
