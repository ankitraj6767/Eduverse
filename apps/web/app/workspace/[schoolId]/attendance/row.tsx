'use client';

import { useActionState, useState } from 'react';
import { attendanceMarkNeedsReload, attendanceMarkUnconfirmed, attendanceStatusLabels, type AttendanceMark } from '../../../../lib/attendance-contracts';
import { saveMark, type AttendanceContext, type MarkState } from './actions';

export function MarkEditor({ context, studentName, current, initialOnly = false }: {
  context: AttendanceContext; studentName: string; current?: AttendanceMark;
  initialOnly?: boolean;
}) {
  const [status, setStatus] = useState<string>(current?.status ?? '');
  const [revision, setRevision] = useState(current?.revision ?? 0);
  const [state, action, pending] = useActionState<MarkState, FormData>(async (previous, form) => {
    if (attendanceMarkNeedsReload(previous.kind)) return previous;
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

  const needsReload = attendanceMarkNeedsReload(state.kind);
  const blocked = pending || needsReload || (initialOnly && revision !== 0);
  return <form className="attendance-editor" action={action} onReset={(event) => event.preventDefault()}
    onSubmit={(event) => { if (blocked) event.preventDefault(); }} aria-label={'Mark attendance for ' + studentName}>
    <input type="hidden" name="expectedRevision" value={revision} />
    <div className="attendance-controls">
      <label className="sr-only" htmlFor={'attendance-' + context.studentId}>Attendance status for {studentName}</label>
      <select id={'attendance-' + context.studentId} name="status" value={status} onChange={(e) => setStatus(e.target.value)}
        required disabled={blocked}>
        <option value="" disabled>Choose status</option>
        {Object.entries(attendanceStatusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select>
      <button type="submit" className="button" disabled={blocked}>{pending ? 'Saving…' : 'Save mark'}</button>
      {needsReload && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload marks</button>}
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
