'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { confirmHelpdeskTicket, prepareHelpdeskTicket, type HelpdeskOutcome, type HelpdeskPrepared } from './actions';
import styles from './helpdesk.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const unverified = { kind: 'error', message: 'We could not verify the result. Retry this same review or check your tickets. Do not start a duplicate request.' } as const;

function Confirmation({ school, selection, cancellation, onEdit }: {
  school: string; selection: string; cancellation: boolean; onEdit?: () => void;
}) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [checked, setChecked] = useState(false);
  const [outcome, setOutcome] = useState<HelpdeskOutcome>();
  const [pending, start] = useTransition();
  const inFlight = useRef(false);
  return <form onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || !checked || inFlight.current || outcome?.kind === 'success' || outcome?.kind === 'denied') return;
    inFlight.current = true;
    start(async () => {
      try { setOutcome(await confirmHelpdeskTicket({ school, selection, confirmed: true })); }
      catch { setOutcome(unverified); }
      finally { inFlight.current = false; }
    });
  }}>
    {!outcome || outcome.kind === 'error' ? <fieldset disabled={!hydrated || pending}>
      <legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={checked} onChange={(event) => setChecked(event.target.checked)} />{' '}
        {cancellation ? 'I confirm cancellation of this ticket.' : 'I confirm the category, subject, and description.'}</label>
      <p className={styles.actions}><button className="button" type="submit" disabled={!checked}>
        {pending ? 'Confirming…' : outcome?.kind === 'error' ? 'Retry same review' : cancellation ? 'Confirm cancellation' : 'Confirm and open ticket'}
      </button>
      {!outcome && onEdit && <button type="button" className="button secondary" onClick={onEdit}>Edit draft</button>}</p>
    </fieldset> : null}
    {outcome && <p role={outcome.kind === 'success' ? 'status' : 'alert'} className={outcome.kind === 'success' ? 'success' : 'alert'}>
      {outcome.message}{outcome.kind === 'success' && <> <a href={outcome.url}>View ticket</a></>}
    </p>}
  </form>;
}

export function HelpdeskCancellationForm(props: { school: string; selection: string }) {
  return <Confirmation {...props} cancellation />;
}
export function HelpdeskDraftForm({ school, selection, category }: { school: string; selection: string; category: string }) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [result, setResult] = useState<HelpdeskPrepared>();
  const [pending, start] = useTransition();
  const heading = useRef<HTMLHeadingElement>(null);
  const reviewed = result?.kind === 'ready';
  useEffect(() => { if (reviewed) heading.current?.focus(); }, [reviewed]);
  if (result?.kind === 'ready') return <section aria-labelledby="helpdesk-review">
    <h3 id="helpdesk-review" tabIndex={-1} ref={heading}>Review your ticket</h3>
    <dl><dt>Category</dt><dd>{result.category}</dd><dt>Subject</dt><dd>{result.title}</dd>
      <dt>Description</dt><dd className={styles.plain}>{result.body}</dd></dl>
    <p>Authorized school support staff can read this ticket. This does not send an email or alert.</p>
    <Confirmation school={school} selection={result.selection} cancellation={false} onEdit={() => setResult(undefined)} />
  </section>;
  return <form aria-label="Prepare a support ticket" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || pending || result?.kind === 'denied') return;
    start(async () => {
      try { setResult(await prepareHelpdeskTicket({ school, selection, title, body })); }
      catch { setResult({ kind: 'error', message: 'We could not prepare a review. No ticket was submitted. Try again.' }); }
    });
  }}>
    <p>Category: <strong>{category}</strong></p>
    <p id="helpdesk-draft-hint">Describe the request without passwords, personal records, or contact details. Attachments are not supported.</p>
    <fieldset disabled={!hydrated || pending || result?.kind === 'denied'}>
      <legend>Ticket details</legend>
      <p><label htmlFor="helpdesk-title">Subject</label><br />
        <input id="helpdesk-title" required maxLength={160} value={title} onChange={(event) => setTitle(event.target.value)} /></p>
      <p><label htmlFor="helpdesk-body">Description</label><br />
        <textarea id="helpdesk-body" required rows={6} maxLength={5000} value={body} onChange={(event) => setBody(event.target.value)}
          aria-describedby="helpdesk-draft-hint" /></p>
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review ticket'}</button>
    </fieldset>
    {result && <p role="alert" className="alert">{result.message}</p>}
  </form>;
}
