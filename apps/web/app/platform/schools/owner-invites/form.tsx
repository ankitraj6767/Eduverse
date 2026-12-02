'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { replacePendingOwnerCode, type RotateState } from './actions';
import {schoolJoinPath} from '../../../../lib/invitation-join-contracts';
import styles from '../platform.module.css';

const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;
const focusOnMount = (element: HTMLElement | null) => { element?.focus(); };

export function RotateOwnerForm() {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [receipt, setReceipt] = useState<{expiresAt:string;schoolId:string}>();
  const [code, setCode] = useState<string>();
  const [revealed, setRevealed] = useState(false);
  const [state, action, pending] = useActionState<RotateState, FormData>(async (_previous, form) => {
    const result = await replacePendingOwnerCode(form);
    if (result.kind !== 'success') return result;
    setReceipt({expiresAt:result.invitation.expiresAt,schoolId:result.schoolId});
    setCode(result.invitation.token);
    setRevealed(false);
    return { kind: 'idle' };
  }, { kind: 'idle' });

  if (receipt) return <section className={'panel ' + styles.panel} aria-labelledby="rotation-complete">
    <h2 id="rotation-complete" tabIndex={-1} ref={focusOnMount}>New owner code created</h2>
    <p className="success" role="status">Any earlier unused owner code is now invalid. No existing owner was replaced and no email was sent.</p>
    <p><a href={schoolJoinPath(receipt.schoolId)}>Join link for this exact school</a></p>
    <p className="hint">Share the link and the separately revealed replacement code privately with the intended owner. The link contains only the School ID. The code can be redeemed only with the matching verified account.</p>
    <p className="hint">Expires <time dateTime={receipt.expiresAt}>{new Date(receipt.expiresAt).toUTCString()}</time>. Reloading, leaving or permanently hiding it removes it from this screen without revoking it.</p>
    {code ? revealed ? <div className={styles.fields}>
      <div><label htmlFor="rotated-owner-code">Private replacement owner code</label><input id="rotated-owner-code" ref={focusOnMount} value={code} readOnly autoComplete="off" spellCheck={false} /></div>
      <div><button type="button" className="button secondary" onClick={() => { setCode(undefined); setRevealed(false); }}>Hide replacement code permanently</button></div>
    </div> : <div className={styles.actions}><button type="button" className="button secondary" onClick={() => setRevealed(true)}>Reveal replacement code once</button></div> :
      <p className="hint" role="status">The replacement code is no longer visible.</p>}
    {!code && <div className={styles.actions}><button className="button" type="button" onClick={() => setReceipt(undefined)}>Back to owner codes</button></div>}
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
