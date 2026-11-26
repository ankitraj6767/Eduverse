'use client';

import { useActionState, useState } from 'react';
import type { z } from 'zod';
import { DELEGABLE_PERMISSIONS, type roleSchema } from '../../../../lib/contracts';
import { saveRole, type RoleSaveState } from './actions';

type Role = z.infer<typeof roleSchema>;

export function RoleForm({ schoolId, effective, role }: { schoolId: string; effective: string[]; role?: Role }) {
  const [label, setLabel] = useState(role?.label ?? '');
  const [selected, setSelected] = useState(role?.permissions ?? []);
  const [revision, setRevision] = useState(role?.revision);
  const allowed = Object.entries(DELEGABLE_PERMISSIONS).filter(([key]) => effective.includes(key));
  const [state, action, pending] = useActionState<RoleSaveState, FormData>(async (_state, form) => {
    const result = await saveRole(schoolId, role?.id, form);
    if (result.saved) {
      setLabel(role ? result.saved.label : '');
      setSelected(role ? result.saved.permissions : []);
      setRevision(role ? result.saved.revision : undefined);
    }
    return result;
  }, { kind: 'idle' });
  return <form action={action} className="panel role-form" aria-labelledby="role-edit-label">
    <h2 id="role-edit-label">{role ? 'Role details' : 'Create a role'}</h2>
    <fieldset disabled={pending} className="role-fields" aria-label="Role fields">
      {role && <input type="hidden" name="expectedRevision" value={revision} />}
      <div>
        <label htmlFor="role-name">Role name</label>
        <input id="role-name" name="label" maxLength={100} autoComplete="off" required value={label} onChange={(e) => setLabel(e.target.value)} />
      </div>
      <fieldset className="role-options">
        <legend>Included permissions</legend>
        <p className="hint">{allowed.length ? 'Only permissions you hold can be added to a role.' : 'Your account has no permissions it can add to this role.'}</p>
        {allowed.map(([key, description]) => <label key={key} className="role-checkbox">
          <input type="checkbox" name="permissions" value={key} checked={selected.includes(key)} onChange={(e) => {
            const checked = e.target.checked;
            setSelected((old) => checked ? [...old, key] : old.filter((item) => item !== key));
          }} />
          {description}
        </label>)}
      </fieldset>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" disabled={pending || state.kind === 'conflict'}>{pending ? 'Saving…' : role ? 'Save role' : 'Create role'}</button>
      {state.kind === 'conflict' && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload latest role</button>}
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
