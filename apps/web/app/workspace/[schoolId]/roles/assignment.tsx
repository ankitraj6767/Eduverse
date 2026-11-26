'use client';

import { useActionState, useState } from 'react';
import { assignSchoolRole, type AssignmentState } from './actions';

export function RoleAssignment({ schoolId, roleId, roleLabel }: { schoolId: string; roleId: string; roleLabel: string }) {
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

  return <form className="panel role-form role-assignment" action={action} aria-labelledby="role-access-label">
    <h2 id="role-access-label">Change role access</h2>
    <p className="hint">For <strong>{roleLabel}</strong>, use the account’s exact identity subject (the ID from your sign-in provider). This form can’t look up, invite, or create members.</p>
    <fieldset disabled={pending} className="role-fields" aria-label="Role access fields">
      <div>
        <label htmlFor="role-subject">Member identity subject</label>
        <input id="role-subject" name="subject" value={subject} onChange={(e) => setSubject(e.target.value)} required maxLength={255} autoComplete="off" spellCheck={false} />
      </div>
      <fieldset className="role-options">
        <legend>Access change</legend>
        <label className="role-checkbox"><input type="radio" name="operation" value="grant" required checked={operation === 'grant'} onChange={(e) => setOperation(e.target.value)} />Grant this role</label>
        <label className="role-checkbox"><input type="radio" name="operation" value="revoke" required checked={operation === 'revoke'} onChange={(e) => setOperation(e.target.value)} />Revoke this role</label>
      </fieldset>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" disabled={pending} type="submit">{pending ? 'Updating…' : 'Update role access'}</button>
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
