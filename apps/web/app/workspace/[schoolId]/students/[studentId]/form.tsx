'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { StudentRecord } from '../../../../../lib/student-record-contracts';
import { saveStudentName, type StudentEditState } from './actions';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;

export function StudentNameForm({ schoolId, record }: { schoolId: string; record: StudentRecord }) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [name, setName] = useState(record.displayName);
  const [revision, setRevision] = useState(record.revision);
  const [state, action, pending] = useActionState<StudentEditState, FormData>(async (previous, form) => {
    if(previous.kind==='conflict'||previous.kind==='unconfirmed')return previous;
    const result = await saveStudentName(schoolId, record.id, form);
    if (result.saved) {
      setName(result.saved.displayName);
      setRevision(result.saved.revision);
    }
    return result;
  }, { kind: 'idle' });
  return <form className="panel role-form" action={action} onReset={(event) => event.preventDefault()} aria-labelledby="student-edit-heading">
    <h2 id="student-edit-heading">Edit display name</h2>
    <fieldset className="academic-fields" disabled={!hydrated || pending} aria-label="Student display name fields">
      <input type="hidden" name="expectedRevision" value={revision} />
      <div><label htmlFor="profile-name">Student display name</label>
        <input id="profile-name" name="displayName" value={name} onChange={(event) => setName(event.target.value)}
          required maxLength={160} autoComplete="off" />
        <p className="hint">This changes the displayed name. The student number will stay the same.</p>
      </div>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" type="submit" disabled={!hydrated || pending || state.kind === 'conflict' || state.kind === 'unconfirmed'}>{pending ? 'Saving…' : 'Save display name'}</button>
      {(state.kind === 'conflict'||state.kind === 'unconfirmed') && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload student record</button>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
