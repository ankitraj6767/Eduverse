'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { attendanceStatusLabels, type AttendanceMark } from '../../../../lib/attendance-contracts';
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
  const [state, action, pending] = useActionState<AssignedMarkState, FormData>(async (_previous, form) => {
    const result = await saveAssignedMark(context, form);
    if (result.saved) {
      setStatus(result.saved.status);
      setRevision(result.saved.revision);
    }
    return result;
  }, { kind: 'idle' });
  const blocked = !hydrated || pending || state.kind === 'conflict' || (initialOnly && revision !== 0);
  return <form className="attendance-editor" action={action} onReset={(event) => event.preventDefault()} aria-label={'Mark attendance for ' + studentName}>
    <input type="hidden" name="expectedRevision" value={revision} />
    <div className="attendance-controls">
      <label className="sr-only" htmlFor={'assigned-mark-' + context.studentId}>Attendance status for {studentName}</label>
      <select id={'assigned-mark-' + context.studentId} value={status} name="status" required disabled={blocked} onChange={(e) => setStatus(e.target.value)}>
        <option value="" disabled>Choose status</option>
        {Object.entries(attendanceStatusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select>
      <button className="button" type="submit" disabled={blocked}>{pending ? 'Saving…' : 'Save mark'}</button>
      {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload marks</button>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
