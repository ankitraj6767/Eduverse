'use client';

import { useActionState, useState } from 'react';
import { changeInvitation, type InviteState } from './actions';

export function InvitationForms({ school }: { school: string }) {
  const [issued, issue, issuing] = useActionState<InviteState, FormData>(
    (_state, form) => changeInvitation(school, 'issue', {kind: 'idle'}, form), {kind: 'idle'},
  );
  const [revoked, revoke, revoking] = useActionState<InviteState, FormData>(
    (_state, form) => changeInvitation(school, 'revoke', {kind: 'idle'}, form), {kind: 'idle'},
  );
  const [dismissed, dismiss] = useState<string>();
  const current = !issuing && issued.invitation?.id !== dismissed ? issued.invitation : undefined;

  return <div className="academic-layout">
    <section className="panel" aria-labelledby="new-invitation">
      <h2 id="new-invitation">Create an invitation</h2>
      <form action={issue} className="academic-form">
        <fieldset className="academic-fields" disabled={issuing} aria-label="Recipient">
          <div><label htmlFor="invite-email">Verified email address</label>
            <input id="invite-email" name="email" type="email" autoComplete="off" maxLength={254} required /></div>
        </fieldset>
        <button className="button" disabled={issuing} type="submit">{issuing ? 'Creating…' : 'Create invitation'}</button>
        {issued.message && <p role={issued.kind === 'error' ? 'alert' : 'status'}>{issued.message}</p>}
      </form>
      {current && <section aria-label="Invitation details" className="academic-fields">
        <p>Send the school ID and code privately to the intended recipient. The app does not send email. Keep the separate invitation ID in case you need to revoke it.</p>
        <label htmlFor="copy-school-id">School ID</label><input id="copy-school-id" readOnly value={school} />
        <label htmlFor="copy-invite-code">Invitation code</label><input id="copy-invite-code" readOnly value={current.token} spellCheck={false} autoComplete="off" />
        <label htmlFor="copy-invite-id">Invitation ID</label><input id="copy-invite-id" readOnly value={current.id} />
        <p>Expires <time dateTime={current.expiresAt}>{new Date(current.expiresAt).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })}</time>.</p>
        <button type="button" className="button secondary" onClick={() => dismiss(current.id)}>Hide invitation details</button>
      </section>}
    </section>
    <form action={revoke} className="panel academic-form" aria-labelledby="revoke-invitation">
      <h2 id="revoke-invitation">Revoke an invitation</h2>
      <p>Revoking an invitation stops it from being used. It does not remove a member who already joined.</p>
      <fieldset className="academic-fields" disabled={revoking} aria-label="Invitation to revoke">
        <div><label htmlFor="revoke-id">Invitation ID</label><input id="revoke-id" name="inviteId" required maxLength={36} autoComplete="off" spellCheck={false} /></div>
      </fieldset>
      <button className="button secondary" disabled={revoking} type="submit">{revoking ? 'Revoking…' : 'Revoke invitation'}</button>
      {revoked.message && <p role={revoked.kind === 'error' ? 'alert' : 'status'}>{revoked.message}</p>}
    </form>
  </div>;
}
