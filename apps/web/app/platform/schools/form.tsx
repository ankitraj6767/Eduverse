'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { createPrivateSchool, type ProvisionState } from './actions';
import type { ProvisionedSchool } from '../../../lib/platform-contracts';
import {schoolJoinPath} from '../../../lib/invitation-join-contracts';
import styles from './platform.module.css';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
// The async action can finish before React commits the receipt heading.
const focusCreatedHeading = (element: HTMLHeadingElement | null) => { element?.focus(); };
type Receipt = Omit<ProvisionedSchool, 'ownerInvitation'> & { expiresAt: string };

export function ProvisionSchoolForm() {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [receipt, setReceipt] = useState<Receipt>();
  const [code, setCode] = useState<string>();
  const [revealed, setRevealed] = useState(false);
  const [state, submit, pending] = useActionState<ProvisionState, FormData>(async (_previous, form) => {
    const result = await createPrivateSchool(form);
    if (result.kind !== 'success') return result;
    const { ownerInvitation, ...school } = result.school;
    setReceipt({ ...school, expiresAt: ownerInvitation.expiresAt });
    setCode(ownerInvitation.token);
    setRevealed(false);
    return { kind: 'idle' };
  }, { kind: 'idle' });

  if (receipt) return <section className={'panel ' + styles.panel} aria-labelledby="private-school-created">
    <h2 id="private-school-created" tabIndex={-1} ref={focusCreatedHeading}>Private school created</h2>
    <p className="success" role="status">{receipt.displayName} is unpublished. You have not been added to this school.</p>
    <dl className={styles.receipt}>
      <div><dt>School code</dt><dd>{receipt.slug}</dd></div>
      <div><dt>School ID</dt><dd>{receipt.id}</dd></div>
    </dl>
    <h3 className={styles.subtitle}>One-time owner invitation</h3>
    <p><a href={schoolJoinPath(receipt.id)}>Join link for this exact school</a></p>
    <p className="hint">Share this link and the separately revealed code privately with the intended owner. The link contains only the School ID. The code can be redeemed only with the matching verified account. No email was sent.</p>
    <p className="hint">Expires <time dateTime={receipt.expiresAt}>{new Date(receipt.expiresAt).toUTCString()}</time>. Reloading, leaving, or permanently hiding the code removes it from this screen without revoking it.</p>
    {code ? revealed ? <div className={styles.fields}>
      <div><label htmlFor="platform-owner-code">Private owner invitation code</label>
        <input id="platform-owner-code" value={code} readOnly autoComplete="off" spellCheck={false} /></div>
      <div><button className="button secondary" type="button" onClick={() => { setCode(undefined); setRevealed(false); }}>Hide code permanently</button></div>
    </div> : <div className={styles.actions}><button className="button secondary" type="button" onClick={() => {
      setRevealed(true);
      requestAnimationFrame(() => document.getElementById('platform-owner-code')?.focus());
    }}>Reveal owner code once</button></div> :
      <p className="hint" role="status">The owner code is no longer visible.</p>}
    {!code && <div className={styles.actions}><button className="button" type="button" onClick={() => setReceipt(undefined)}>Set up another private school</button></div>}
  </section>;

  return <form className={'panel ' + styles.panel} action={submit} aria-label="Create private school" onReset={(event) => event.preventDefault()}>
    <h2>Private school details</h2>
    <fieldset className={styles.fields} disabled={!hydrated || pending} aria-label="School and owner details">
      <div><label htmlFor="platform-name">School name</label><input id="platform-name" name="displayName" required maxLength={160} /></div>
      <div><label htmlFor="platform-slug">School code</label>
        <input id="platform-slug" name="slug" maxLength={63} required pattern="[a-z0-9]+(-[a-z0-9]+)*" spellCheck={false}
          autoCapitalize="none" aria-describedby="platform-slug-hint" />
        <p id="platform-slug-hint" className="hint">Use lowercase letters, numbers and single hyphens between words.</p>
      </div>
      <div><label htmlFor="platform-color">Brand color</label><input id="platform-color" name="brandColor" type="color" defaultValue="#385347" /></div>
      <div className={styles.columns}>
        <div><label htmlFor="platform-zone">Time zone</label><input id="platform-zone" name="timezone" maxLength={64} required placeholder="Asia/Kolkata" /></div>
        <div><label htmlFor="platform-locale">Language tag</label><input id="platform-locale" name="locale" maxLength={35} required placeholder="en-IN" /></div>
      </div>
      <div><label htmlFor="platform-email">Owner’s verified email</label>
        <input id="platform-email" name="ownerEmail" type="email" required maxLength={254} autoComplete="off" />
        <p className="hint">Use the intended owner’s verified sign-in email. Eduverse will not send them a message.</p>
      </div>
      <label className="role-checkbox"><input name="confirm" type="checkbox" required />I confirm the school details and intended owner.</label>
    </fieldset>
    <div className={styles.actions}><button className="button" type="submit" disabled={!hydrated || pending}>
      {pending ? 'Creating…' : 'Create private school and owner code'}
    </button></div>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
  </form>;
}
