'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { replacePendingOwnerCode, type RotateState } from './actions';
import styles from '../platform.module.css';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;

export function RotateOwnerForm() {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [expiration, setExpiration] = useState<string>();
  const [code, setCode] = useState<string>();
  const [revealed, setRevealed] = useState(false);
  const [state, action, pending] = useActionState<RotateState, FormData>(async (_previous, form) => {
    const result = await replacePendingOwnerCode(form);
    if (result.kind !== 'success') return result;
    setExpiration(result.invitation.expiresAt);
    setCode(result.invitation.token);
    setRevealed(false);
    requestAnimationFrame(() => document.getElementById('rotation-complete')?.focus());
    return { kind: 'idle' };
  }, { kind: 'idle' });

  if (expiration) return <section className={'panel ' + styles.panel} aria-labelledby="rotation-complete">
    <h2 id="rotation-complete" tabIndex={-1}>New owner code created</h2>
    <p className="success" role="status">Any earlier unused owner code is now invalid. No existing owner was replaced and no email was sent.</p>
    <p className="hint">Share this code privately with the intended owner. It can be redeemed only with the matching verified account.</p>
    <p className="hint">Expires <time dateTime={expiration}>{new Date(expiration).toUTCString()}</time>. Reloading, leaving or permanently hiding it removes it from this screen without revoking it.</p>
    {code ? revealed ? <div className={styles.fields}>
      <div><label htmlFor="rotated-owner-code">Private replacement owner code</label><input id="rotated-owner-code" value={code} readOnly autoComplete="off" spellCheck={false} /></div>
      <div><button type="button" className="button secondary" onClick={() => { setCode(undefined); setRevealed(false); }}>Hide replacement code permanently</button></div>
    </div> : <div className={styles.actions}><button type="button" className="button secondary" onClick={() => {
      setRevealed(true);
      requestAnimationFrame(() => document.getElementById('rotated-owner-code')?.focus());
    }}>Reveal replacement code once</button></div> :
      <p className="hint" role="status">The replacement code is no longer visible.</p>}
    {!code && <div className={styles.actions}><button className="button" type="button" onClick={() => setExpiration(undefined)}>Back to owner codes</button></div>}
  </section>;

  return <form action={action} onReset={(event) => event.preventDefault()} className={'panel ' + styles.panel} aria-label="Replace pending owner code">
    <h2>Replacement details</h2>
    <fieldset className={styles.fields} disabled={!hydrated || pending} aria-label="School and recipient">
      <div><label htmlFor="rotation-school">School ID</label>
        <input id="rotation-school" name="schoolId" required maxLength={36} autoCapitalize="none" autoComplete="off" spellCheck={false} /></div>
      <div><label htmlFor="rotation-email">Owner’s verified email</label>
        <input id="rotation-email" name="email" type="email" required maxLength={254} autoComplete="off" /></div>
      <label className="role-checkbox"><input name="confirm" type="checkbox" required />I confirm that this invalidates any earlier unused owner code.</label>
    </fieldset>
    <div className={styles.actions}><button className="button" type="submit" disabled={!hydrated || pending}>{pending ? 'Replacing…' : 'Replace owner code'}</button></div>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
  </form>;
}
