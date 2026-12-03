'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { assignSchoolRole, type AssignmentState } from './actions';

const subscribe = () => () => {};
const clientReady = () => true;
const serverReady = () => false;

export function RoleAssignment({ schoolId, roleId, roleLabel, subjects }: {
  schoolId: string; roleId: string; roleLabel: string; subjects: string[];
}) {
  const ready = useSyncExternalStore(subscribe, clientReady, serverReady);
  const [subject, setSubject] = useState('');
  const [operation, setOperation] = useState('');
  const [state, action, pending] = useActionState<AssignmentState, FormData>(async (_previous, form) => {
    const result = await assignSchoolRole(schoolId, roleId, form);
    if (result.kind === 'success') {
      setSubject('');
      setOperation('');
    }
    return result;
  }, { kind: 'idle' });

  // Both choices are controlled by React. Don't let the initial HTML
  // collect or submit access changes before its handlers are available.
  const unavailable = !ready || pending;
  return <form className="panel role-form role-assignment" action={action} onReset={(event) => event.preventDefault()}
    onSubmit={(event) => { if (unavailable) event.preventDefault(); }} aria-labelledby="role-access-label">
    <h2 id="role-access-label">Change role access</h2>
    <p className="hint">For <strong>{roleLabel}</strong>, choose an active member. Match the identity subject with the account’s exact ID from your sign-in provider.</p>
    <fieldset disabled={unavailable} className="role-fields" aria-label="Role access fields">
      <div>
        <label htmlFor="role-subject">Member identity subject</label>
        <select id="role-subject" name="subject" value={subject} onChange={(e) => setSubject(e.target.value)} required>
          <option value="" disabled>Choose an active member</option>
          {subjects.map((item) => <option key={item} value={item}>{item}</option>)}
        </select>
        {subject && <p className="hint member-selected">Selected ID: <code>{subject}</code></p>}
      </div>
      <fieldset className="role-options">
        <legend>Access change</legend>
        <label className="role-checkbox"><input type="radio" name="operation" value="grant" required checked={operation === 'grant'} onChange={(e) => setOperation(e.target.value)} />Grant this role</label>
        <label className="role-checkbox"><input type="radio" name="operation" value="revoke" required checked={operation === 'revoke'} onChange={(e) => setOperation(e.target.value)} />Revoke this role</label>
      </fieldset>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" disabled={unavailable} type="submit">{pending ? 'Updating…' : 'Update role access'}</button>
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
