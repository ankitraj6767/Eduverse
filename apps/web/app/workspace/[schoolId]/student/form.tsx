'use client';

import { useActionState, useState } from 'react';
import { studentFeedbackRoute, studentSubmissionReceiptRoute } from '../../../../lib/student-feedback-contracts';
import { STUDENT_ANSWER_LIMIT, UNCONFIRMED_STUDENT_ANSWER, ownHomeworkAnswerInput, type OwnHomeworkAnswer } from '../../../../lib/student-homework-contracts';
import styles from '../homework/homework.module.css';
import { submitAnswer, type AnswerState } from './actions';

function needsReload(state: AnswerState) {
  return state.kind === 'conflict' || state.kind === 'unconfirmed';
}

function isLocked(state: AnswerState) {
  return needsReload(state) || state.kind === 'closed' || state.kind === 'unavailable';
}

export function StudentAnswerForm({ schoolId, workId, initial, feedbackBase, assignmentFingerprint, after }: {
  schoolId: string; workId: string; initial?: OwnHomeworkAnswer; feedbackBase: string; assignmentFingerprint: string; after?: string;
}) {
  const [answer, setAnswer] = useState(initial?.answer ?? '');
  const [saved, setSaved] = useState(initial);
  const [state, action, pending] = useActionState<AnswerState, FormData>(async (previous, form) => {
    if (isLocked(previous)) return previous;
    if (previous.kind === 'success' && previous.saved) {
      const queued = ownHomeworkAnswerInput.safeParse({ answer: form.get('answer'), expectedRevision: form.get('expectedRevision') });
      // A queued duplicate still carries the revision just consumed by this exact receipt.
      // A fresh revision or different draft must follow the ordinary submission checks.
      if (queued.success && queued.data.expectedRevision + 1 === previous.saved.revision &&
          queued.data.answer === previous.saved.answer) return previous;
    }
    let result: AnswerState;
    try {
      result = await submitAnswer(schoolId, workId, form);
    } catch {
      return { kind: 'unconfirmed', message: UNCONFIRMED_STUDENT_ANSWER };
    }
    if (result.kind === 'success' && result.saved) {
      setSaved(result.saved);
      setAnswer(result.saved.answer);
    }
    return result;
  }, { kind: 'idle' });
  const reload = needsReload(state);
  const unavailable = state.kind === 'unavailable';
  const locked = isLocked(state);
  return <form className={styles.form} action={action} onReset={(event) => event.preventDefault()} aria-labelledby="written-answer">
    <h2 id="written-answer">Your written answer</h2>
    {saved && !unavailable && <p className="hint">Last submitted: <time dateTime={saved.submittedAt}>{new Date(saved.submittedAt).toISOString().slice(0, 16).replace('T', ' ')} UTC</time></p>}
    <input type="hidden" name="expectedRevision" value={saved?.revision ?? 0} />
    <label htmlFor="student-answer">Answer (plain text)</label>
    <textarea id="student-answer" name="answer" required maxLength={STUDENT_ANSWER_LIMIT} value={answer}
      readOnly={pending || locked} aria-describedby="student-answer-limit" onChange={(event) => setAnswer(event.target.value)} />
    <p className="hint" id="student-answer-limit">{answer.length} / {STUDENT_ANSWER_LIMIT} characters. Your teacher can read answers you submit.</p>
    <div className={styles.inlineActions}>
      <button type="submit" className="button" disabled={pending || locked}>{pending ? 'Submitting…' : saved ? 'Submit revised answer' : 'Submit answer'}</button>
      {saved && !pending && !reload && !unavailable && <>
        <a className="button secondary" referrerPolicy="no-referrer"
          href={studentSubmissionReceiptRoute(feedbackBase, workId, assignmentFingerprint, saved.revision, after)}>View submission receipt</a>
        <a className="button secondary"
          href={studentFeedbackRoute(feedbackBase, workId, assignmentFingerprint, saved.revision, after)}>View feedback</a>
      </>}
      {reload && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload latest answer</button>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
