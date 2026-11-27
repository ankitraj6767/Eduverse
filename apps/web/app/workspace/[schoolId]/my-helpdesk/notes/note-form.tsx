'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { confirmMemberHelpdeskNote, prepareMemberHelpdeskNote, type PreparedHelpdeskNote, type SavedHelpdeskNote } from './actions';
import styles from '../helpdesk.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const noAcknowledgment = { kind: 'error', message: 'We could not verify the result. Retry this same review or check the history. Do not create a duplicate note.' } as const;

export function HelpdeskNoteForm({ school, selection }: { school: string; selection: string }) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [pending, start] = useTransition();
  const [draft, setDraft] = useState('');
  const [prepared, setPrepared] = useState<PreparedHelpdeskNote>();
  const [confirmed, setConfirmed] = useState(false);
  const [saved, setSaved] = useState<SavedHelpdeskNote>();
  const heading = useRef<HTMLHeadingElement>(null);
  const inFlight = useRef(false);
  const reviewed = prepared?.kind === 'ready';
  useEffect(() => { if (reviewed) heading.current?.focus(); }, [reviewed]);

  if (prepared?.kind === 'ready') return <section aria-labelledby="review-follow-up">
    <h3 id="review-follow-up" tabIndex={-1} ref={heading}>Review your follow-up</h3>
    <p className={styles.plain}>{prepared.body}</p>
    <p>This note becomes part of the ticket history and cannot be edited or removed here. No notification is sent.</p>
    <form onSubmit={(event) => {
      event.preventDefault();
      if (!hydrated || !confirmed || inFlight.current || (saved && saved.kind !== 'error')) return;
      inFlight.current = true;
      start(async () => {
        try { setSaved(await confirmMemberHelpdeskNote({ school, selection: prepared.selection, confirmed: true })); }
        catch { setSaved(noAcknowledgment); }
        finally { inFlight.current = false; }
      });
    }}>
      {(!saved || saved.kind === 'error') && <fieldset disabled={!hydrated || pending}>
        <legend>Confirm this exact note</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />{' '}
          I confirm adding this note to this ticket.</label>
        <p className={styles.actions}>
          <button className="button" disabled={!confirmed} type="submit">
            {pending ? 'Adding…' : saved?.kind === 'error' ? 'Retry same review' : 'Confirm and add note'}
          </button>
          {!saved && <button className="button secondary" type="button" onClick={() => {
            setPrepared(undefined); setConfirmed(false);
          }}>Edit note</button>}
        </p>
      </fieldset>}
      {saved && <p role={saved.kind === 'success' ? 'status' : 'alert'} className={saved.kind === 'success' ? 'success' : 'alert'}>
        {saved.kind === 'success' ? <>Note recorded. <a href={saved.url}>View saved note</a></> : saved.message}
      </p>}
    </form>
  </section>;

  return <form aria-labelledby="prepare-follow-up" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || inFlight.current || prepared?.kind === 'denied') return;
    inFlight.current = true;
    start(async () => {
      try { setPrepared(await prepareMemberHelpdeskNote({ school, selection, body: draft })); }
      catch { setPrepared({ kind: 'error', message: 'We could not prepare a review. No note was submitted. Try again.' }); }
      finally { inFlight.current = false; }
    });
  }}>
    <h3 id="prepare-follow-up">Add a follow-up</h3>
    <p id="follow-up-guidance">Use plain text. Do not include passwords, personal records, or contact details. No attachments.</p>
    <fieldset disabled={!hydrated || pending || prepared?.kind === 'denied'}>
      <legend>Follow-up details</legend>
      <p><label htmlFor="helpdesk-note">Note</label><br />
        <textarea required id="helpdesk-note" aria-describedby="follow-up-guidance" rows={5} maxLength={2400} value={draft}
          onChange={(event) => setDraft(event.target.value)} /></p>
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review note'}</button>
    </fieldset>
    {prepared && <p className="alert" role="alert">{prepared.message}</p>}
  </form>;
}
