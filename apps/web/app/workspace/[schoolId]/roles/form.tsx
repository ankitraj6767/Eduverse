'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { z } from 'zod';
import { MAX_ROLE_PERMISSIONS, type roleSchema } from '../../../../lib/contracts';
import { groupRoleCapabilities, type RoleCapability } from '../../../../lib/role-capabilities';
import { saveRole, type RoleSaveState } from './actions';

type Role = z.infer<typeof roleSchema>;
const subscribe = () => () => {};
const readySnapshot = () => true;
const serverSnapshot = () => false;

export function RoleForm({ schoolId, catalog, role }: { schoolId: string; catalog: RoleCapability[]; role?: Role }) {
  const ready = useSyncExternalStore(subscribe, readySnapshot, serverSnapshot);
  const [label, setLabel] = useState(role?.label ?? '');
  const [selected, setSelected] = useState(role?.permissions ?? []);
  const [revision, setRevision] = useState(role?.revision);
  const groups = groupRoleCapabilities(catalog);
  const [state, action, pending] = useActionState<RoleSaveState, FormData>(async (_state, form) => {
    const result = await saveRole(schoolId, role?.id, form);
    if (result.saved) {
      setLabel(role ? result.saved.label : '');
      setSelected(role ? result.saved.permissions : []);
      setRevision(role ? result.saved.revision : undefined);
    }
    return result;
  }, { kind: 'idle' });
  const unavailable = !ready || pending;
  return <form action={action} className="panel role-form" onSubmit={(event) => { if (unavailable) event.preventDefault(); }} aria-labelledby="role-edit-label">
    <h2 id="role-edit-label">{role ? 'Role details' : 'Create a role'}</h2>
    <fieldset disabled={unavailable} className="role-fields" aria-label="Role fields">
      {role && <input type="hidden" name="expectedRevision" value={revision} />}
      <div>
        <label htmlFor="role-name">Role name</label>
        <input id="role-name" name="label" maxLength={100} autoComplete="off" required value={label} onChange={(e) => setLabel(e.target.value)} />
      </div>
      <fieldset className="role-options" aria-describedby="role-permission-count">
        <legend>Included permissions</legend>
        <p className="hint">{groups.length ? 'Choose from the permissions you can delegate for this school.' : 'No permissions are available for you to delegate in this school.'}</p>
        <p id="role-permission-count" className="hint" aria-live="polite">{selected.length} of {MAX_ROLE_PERMISSIONS} permissions selected</p>
        {groups.map(([group, permissions]) => <fieldset key={group} className="role-options">
          <legend>{group}</legend>
          {permissions.map(({ key, label }) => <label key={key} className="role-checkbox">
            <input type="checkbox" name="permissions" value={key} checked={selected.includes(key)}
              disabled={!selected.includes(key) && selected.length >= MAX_ROLE_PERMISSIONS} onChange={(event) => {
                const checked = event.target.checked;
                setSelected((old) => {
                  if (!checked) return old.filter((item) => item !== key);
                  return old.length < MAX_ROLE_PERMISSIONS && !old.includes(key) ? [...old, key] : old;
                });
              }} />
            {label}
          </label>)}
        </fieldset>)}
      </fieldset>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" type="submit" disabled={unavailable || state.kind === 'conflict'}>{pending ? 'Saving…' : role ? 'Save role' : 'Create role'}</button>
      {state.kind === 'conflict' && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload latest role</button>}
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>;
}
