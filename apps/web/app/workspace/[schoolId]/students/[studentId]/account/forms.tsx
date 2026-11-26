'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { StudentAccountInvite } from '../../../../../../lib/student-account-contracts';
import { changeStudentAccount, type AccountState } from './actions';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
const idle: AccountState = { kind: 'idle' };
const focusOnMount = (element: HTMLElement | null) => { element?.focus(); };
type Scope = { schoolId: string; studentId: string };
function Message({ state }: { state: AccountState }) {
  const success = state.kind === 'success';
  return state.message && <p role={success ? 'status' : 'alert'} className={success ? 'success' : 'alert'}>{state.message}</p>;
}

export function StudentAccountInviteForm({ schoolId, studentId }: Scope) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [invite, setInvite] = useState<Omit<StudentAccountInvite, 'token'>>();
  const [code, setCode] = useState<string>();
  const [revealed, setRevealed] = useState(false);
  const [issued, issue, issuing] = useActionState<AccountState, FormData>(async (_previous, form) => {
    const result = await changeStudentAccount(schoolId, studentId, { kind: 'invite' }, form);
    if (result.invite) {
      const { token, ...details } = result.invite;
      setInvite(details);
      setCode(token);
      setRevealed(false);
    }
    return { kind: result.kind, message: result.message };
  }, idle);
  const [revoked, revoke, revoking] = useActionState<AccountState, FormData>(async (_previous, form) => {
    if (!invite) return idle;
    const result = await changeStudentAccount(schoolId, studentId, { kind: 'revoke-invite', inviteId: invite.id }, form);
    if (result.kind === 'success') {
      setInvite(undefined);
      setCode(undefined);
      setRevealed(false);
    }
    return result;
  }, idle);

  return <section className="panel" aria-labelledby="student-account-invite">
    <h2 id="student-account-invite">Invite a student account</h2>
    <p className="hint">The code can only be redeemed by the verified sign-in account you enter. Share it privately. Eduverse does not send an email.</p>
    <form className="academic-fields" action={issue} aria-label="Create student account invitation">
      <fieldset disabled={!hydrated || issuing || !!invite} className="role-fields" aria-label="Student invitation details">
        <label htmlFor="student-verified-email">Student’s verified sign-in email</label>
        <input id="student-verified-email" name="email" type="email" autoComplete="off" required maxLength={254} />
        <label className="role-checkbox"><input type="checkbox" name="confirm" required />I verified the student’s identity and the school has the required consent.</label>
        <button type="submit" className="button">{issuing ? 'Creating…' : 'Create invitation'}</button>
      </fieldset>
      {(issued.kind !== 'success' || invite) && <Message state={issued} />}
    </form>
    {invite && <div className="empty">
      <p className="hint">Expires <time dateTime={invite.expiresAt}>{new Date(invite.expiresAt).toUTCString()}</time>. Reloading or hiding the code does not cancel the invitation.</p>
      {code ? revealed ? <div className="academic-fields">
        <label htmlFor="student-private-code">Private student invitation code</label>
        <input id="student-private-code" ref={focusOnMount} value={code} readOnly autoComplete="off" spellCheck={false} />
        <button type="button" className="button secondary" onClick={() => { setCode(undefined); setRevealed(false); }}>Hide code permanently</button>
      </div> : <button type="button" className="button secondary" onClick={() => setRevealed(true)}>Reveal private code</button> : <p className="hint" tabIndex={-1} ref={focusOnMount}>The invitation code is no longer shown.</p>}
      <form className="academic-fields" action={revoke} aria-label="Revoke pending student invitation">
        <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={revoking} />Confirm canceling this pending code</label>
        <button type="submit" className="button secondary" disabled={revoking}>{revoking ? 'Canceling…' : 'Cancel pending invitation'}</button>
      </form>
    </div>}
    {(revoked.kind !== 'success' || !invite) && <Message state={revoked} />}
  </section>;
}

export function RevokeStudentAccountForm({ schoolId, studentId }: Scope) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [state, action, pending] = useActionState<AccountState, FormData>(
    (_previous, form) => changeStudentAccount(schoolId, studentId, { kind: 'revoke-link' }, form), idle);
  return <form className="academic-fields" action={action} aria-label="Remove linked student account">
    <p className="hint">This blocks this student account from the student workspace without deleting the underlying student record.</p>
    <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={!hydrated || pending} />Confirm removing student workspace access</label>
    <button type="submit" className="button secondary" disabled={!hydrated || pending}>{pending ? 'Removing…' : 'Remove student account access'}</button>
    <Message state={state} />
  </form>;
}
