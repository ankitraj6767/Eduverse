'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { confirmSportsTeam, prepareSportsTeam, type SportsResult, type SportsReview } from './actions';

const subscribe = () => () => {};
const clientReady = () => true;
const serverReady = () => false;

export function SportsTeamForm({ school, list }: { school: string; list: string }) {
  const ready = useSyncExternalStore(subscribe, clientReady, serverReady);
  const [code, setCode] = useState('');
  const [label, setLabel] = useState('');
  const [review, setReview] = useState<SportsReview>();
  const [result, setResult] = useState<SportsResult>();
  const [checked, setChecked] = useState(false);
  const [pending, start] = useTransition();
  const busy = useRef(false);
  const submitted = useRef(false);
  const reviewHeading = useRef<HTMLHeadingElement>(null);
  const inReview = review?.kind === 'review';
  useEffect(() => { if (inReview) reviewHeading.current?.focus(); }, [inReview]);

  if (result) return <div>
    <p role={result.kind === 'created' ? 'status' : 'alert'}>
      {result.kind === 'created' ? 'Sports team created.' : result.message}
    </p>
    <p><a href={list}>Check team catalogue</a></p>
  </div>;

  if (review?.kind === 'review') return <section aria-labelledby="sports-review">
    <h3 id="sports-review" tabIndex={-1} ref={reviewHeading}>Review this sports team</h3>
    <dl><dt>Team code</dt><dd>{review.team.code}</dd><dt>Team label</dt><dd>{review.team.label}</dd></dl>
    <form onSubmit={(event) => {
      event.preventDefault();
      if (!ready || !checked || submitted.current) return;
      submitted.current = true;
      start(async () => {
        try { setResult(await confirmSportsTeam({ school, ticket: review.ticket, confirmed: true })); }
        catch { setResult({ kind: 'stop', message: 'We could not verify whether the team was created. Check the catalogue before trying again.' }); }
      });
    }}>
      <fieldset disabled={!ready || pending}>
        <legend>Confirm the reviewed entry</legend>
        <label><input type="checkbox" checked={checked} onChange={(event) => setChecked(event.target.checked)} />{' '}
          I confirm this team code and label.</label>
        <p><button className="button" disabled={!checked} type="submit">{pending ? 'Submitting…' : 'Create sports team'}</button>{' '}
          <button className="button secondary" type="button" onClick={() => {
            if (!submitted.current) { setReview(undefined); setChecked(false); }
          }}>Edit details</button></p>
      </fieldset>
    </form>
  </section>;

  return <form aria-label="Draft a sports team" onSubmit={(event) => {
    event.preventDefault();
    if (!ready || busy.current || submitted.current) return;
    busy.current = true;
    start(async () => {
      try { setReview(await prepareSportsTeam({ school, team: { code, label } })); }
      catch { setReview({ kind: 'stop', message: 'Could not prepare the review. No team was submitted.' }); }
      finally { busy.current = false; }
    });
  }}>
    <fieldset disabled={!ready || pending}>
      <legend>New sports team details</legend>
      <p><label>Team code <input required maxLength={32} value={code} onChange={(event) => setCode(event.target.value)} /></label></p>
      <p><label>Team label <input required maxLength={200} value={label} onChange={(event) => setLabel(event.target.value)} /></label></p>
      <p><button className="button" type="submit">{pending ? 'Checking…' : 'Review team'}</button></p>
    </fieldset>
    {review?.kind === 'stop' && <p role="alert">{review.message}</p>}
  </form>;
}
