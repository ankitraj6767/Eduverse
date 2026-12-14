'use client';

import { useActionState, useRef, useState, useSyncExternalStore } from 'react';
import {schoolJoinPath} from '../../../../../../lib/invitation-join-contracts';
import type { GuardianInvite } from '../../../../../../lib/guardian-contracts';
import { changeGuardianAccess, type GuardianState } from './actions';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
const initial: GuardianState = { kind: 'idle' };

function Message({ state }: { state: GuardianState }) {
  return state.message ? <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p> : null;
}

export function GuardianInviteForm({ schoolId, studentId, admission }: { schoolId: string; studentId: string; admission?:{selection:string;retry:string} }) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [invite, setInvite] = useState<GuardianInvite>();
  const [revocation, setRevocation] = useState<GuardianState>();
  const issuance = useRef(0);
  const [state, action, pending] = useActionState<GuardianState, FormData>(async (_previous, form) => {
    issuance.current++;
    setRevocation(undefined);
    const result = await changeGuardianAccess({ schoolId, studentId, ...(admission?{admission:admission.selection}:{}) }, { kind: 'invite' }, form);
    setInvite(result.invite);
    return { kind: result.kind, message: result.message };
  }, initial);
  const [, revoke, revoking] = useActionState<GuardianState, FormData>(async (_previous, form) => {
    if (!invite) return initial;
    const { id: inviteId } = invite;
    const attempt = issuance.current;
    const result = await changeGuardianAccess({ schoolId, studentId }, { kind: 'revoke-invite', inviteId }, form);
    // The earlier invitation may finish revoking after staff starts a new
    // deliberate issuance. Its result cannot describe or clear the new code.
    if (issuance.current === attempt) {
      if (result.kind === 'success') setInvite((current) => current?.id === inviteId ? undefined : current);
      setRevocation(result);
    }
    return result;
  }, initial);

  return <section className="panel" aria-labelledby="guardian-invite-heading">
    <h2 id="guardian-invite-heading">Create guardian invitation</h2>
    <p className="hint">Use the email for the recipient’s verified sign-in account. Eduverse does not send an email or determine custody.</p>
    {state.kind==='unconfirmed'?<p><a className="button secondary"
      href={admission?.retry??'/workspace/'+schoolId+'/students/'+studentId+'/guardians'}>
      {admission?'Check this enrollment and current guardian access':'Check current guardian access for this student'}
    </a></p>:
    <form className="academic-fields" action={action} aria-label="Issue guardian invitation">
      <label htmlFor="guardian-email">Verified account email</label>
      <input id="guardian-email" name="email" type="email" autoComplete="off" maxLength={254} required disabled={!hydrated || pending || !!invite} />
      {admission&&<label className="role-checkbox"><input type="checkbox" name="confirmEnrollment" value="yes" required
        disabled={!hydrated||pending||!!invite}/> I confirm this enrolled student and intended guardian account.</label>}
      <button className="button" type="submit" disabled={!hydrated || pending || !!invite}>{pending ? 'Creating…' : 'Create invitation'}</button>
    </form>}
    {!invite && <Message state={revocation?.kind === 'success' ? revocation : state} />}
    {invite && <div className="empty" aria-label="Private invitation credentials">
      <p className="success" role="status">Invitation created. Share the one-time code privately with the intended person.</p>
      {admission&&<p><a href={schoolJoinPath(schoolId)}>Join link for this exact school</a>. Share it separately from the private code.</p>}
      <label htmlFor="guardian-invite-code">Private invitation code</label>
      <input id="guardian-invite-code" type="text" value={invite.token} readOnly spellCheck={false} autoComplete="off" style={{ width: '100%', minWidth: 0 }} />
      <p className="hint">Expires <time dateTime={invite.expiresAt}>{new Date(invite.expiresAt).toUTCString()}</time>. The code is only shown here. Refreshing or hiding it does not revoke it.</p>
      <div className="branding-buttons"><button type="button" className="button secondary" onClick={() => setInvite(undefined)}>Hide code</button></div>
      <form className="academic-fields" action={revoke} aria-label="Revoke pending guardian invitation">
        <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={revoking} />Confirm revoking this pending invitation</label>
        <button className="button secondary" type="submit" disabled={revoking}>{revoking ? 'Revoking…' : 'Revoke invitation'}</button>
        {revocation && <Message state={revocation} />}
      </form>
    </div>}
  </section>;
}

export function GuardianRevokeForm({ schoolId, studentId, subject }: { schoolId: string; studentId: string; subject: string }) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [state, action, pending] = useActionState<GuardianState, FormData>((_previous, form) =>
    changeGuardianAccess({ schoolId, studentId }, { kind: 'revoke-link', subject }, form), initial);

  return <details>
    <summary>Revoke access</summary>
    <form className="academic-fields" action={action} aria-label={'Revoke guardian ' + subject}>
      <p className="hint">This removes only the link to this student. Other school access is unchanged.</p>
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={!hydrated || pending} />Confirm removing this guardian’s access</label>
      <button className="button secondary" type="submit" disabled={!hydrated || pending}>{pending ? 'Revoking…' : 'Confirm revoke'}</button>
      <Message state={state} />
    </form>
  </details>;
}
