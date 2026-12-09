'use client';

import { useEffect, useId, useRef, useState, useSyncExternalStore, useTransition } from 'react';
import { prepareQuizReview, confirmQuizAttempt, type ConfirmedQuiz } from './actions';
import styles from './quizzes.module.css';

const subscribe = () => () => {};
const hydrated = () => true;
const onServer = () => false;

export function QuizAnswers({ school, selection, items, initialPicks }: {
  school: string; selection: string; items: { position: number; prompt: string; choices: string[] }[];
  initialPicks?: readonly number[];
}) {
  const ready = useSyncExternalStore(subscribe, hydrated, onServer);
  const [picks, setPicks] = useState<(number | null)[]>(() => initialPicks ? [...initialPicks] : Array(items.length).fill(null));
  const [message, setMessage] = useState<string>();
  const [pending, start] = useTransition();
  return <form aria-label="Answer quiz questions" onSubmit={(event) => {
    event.preventDefault();
    if (!ready || pending || picks.some((item) => item === null)) return;
    setMessage(undefined);
    start(async () => {
      try {
        const reply = await prepareQuizReview({ school, selection, picks });
        if (reply.kind === 'ready') window.location.assign(reply.href);
        else setMessage(reply.message);
      } catch { setMessage('We could not prepare your review. Nothing was submitted.'); }
    });
  }}>
    {items.map((question, index) => <fieldset key={question.position} className={styles.question} disabled={!ready || pending}>
      <legend className={styles.plain}>{question.position}. {question.prompt}</legend>
      {question.choices.map((choice, pick) => <label key={pick}>
        <input type="radio" name={'question-' + question.position} required checked={picks[index] === pick}
          onChange={() => { setMessage(undefined); setPicks((items) => items.map((item, n) => n === index ? pick : item)); }} />
        {' '}{choice}
      </label>)}
    </fieldset>)}
    <p aria-live="polite">{picks.filter((p) => p !== null).length} of {items.length} answered.</p>
    <button className="button" type="submit" disabled={!ready || pending || picks.some((item) => item === null)}>
      {pending ? 'Preparing review…' : 'Review answers'}</button>
    {message && <p className="alert" role="alert">{message}</p>}
  </form>;
}
export function ConfirmQuiz({ school, selection, paperHref }: { school: string; selection: string; paperHref: string }) {
  const ready = useSyncExternalStore(subscribe, hydrated, onServer);
  const [confirmed, setConfirmed] = useState(false);
  const [outcome, setOutcome] = useState<ConfirmedQuiz>();
  const [pending, start] = useTransition();
  const form = useRef<HTMLFormElement>(null);
  const retry = useRef<HTMLButtonElement>(null);
  const notice = useRef<HTMLParagraphElement>(null);
  const noticeId = useId();
  useEffect(() => {
    const formNode = form.current;
    if (!outcome || pending || !formNode) return;
    const document = formNode.ownerDocument;
    const active = document.activeElement;
    // A completed attempt removes its submit button. Don’t strand keyboard focus, but
    // don’t move it back here if the learner navigated to another control while waiting.
    if (active && active !== document.body && !formNode.contains(active)) return;
    (outcome.kind === 'unknown' ? retry.current : notice.current)?.focus();
  }, [outcome, pending]);
  return <form ref={form} aria-label="Confirm exact quiz submission" onSubmit={(event) => {
    event.preventDefault();
    if (!ready || !confirmed || pending || outcome?.kind === 'saved' || outcome?.kind === 'denied') return;
    start(async () => {
      try { setOutcome(await confirmQuizAttempt({ school, selection, confirmed })); }
      catch { setOutcome({ kind: 'unknown', message: 'We could not confirm submission. Retry this same review to send the same answers.' }); }
    });
  }}>
    {outcome?.kind !== 'saved' && outcome?.kind !== 'denied' && <fieldset disabled={!ready || pending}>
      <legend>Confirm one scored attempt</legend>
      <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />
        {' '}I confirm these exact answers and understand they cannot be changed after submission.</label>
      <p><button ref={retry} className="button" type="submit" disabled={!confirmed}
        aria-describedby={outcome?.kind === 'unknown' ? noticeId : undefined}>{pending ? 'Submitting…' :
        outcome?.kind === 'unknown' ? 'Retry same submission' : 'Submit quiz'}</button></p>
    </fieldset>}
    {!pending && !outcome && <p><a href={paperHref}>Return to the paper before submitting</a></p>}
    {outcome?.kind === 'saved' ? <p ref={notice} tabIndex={-1} className="success" role="status">Quiz submitted. Score: {outcome.score.score} out of {outcome.score.total}.</p> :
      outcome && <p ref={notice} id={noticeId} tabIndex={outcome.kind === 'denied' ? -1 : undefined}
        className="alert" role="alert">{outcome.message}</p>}
  </form>;
}
