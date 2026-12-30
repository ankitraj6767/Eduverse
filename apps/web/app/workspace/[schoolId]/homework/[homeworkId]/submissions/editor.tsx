'use client';

import { useActionState, useSyncExternalStore } from 'react';
import type { HomeworkFeedback, ReviewScope } from '../../../../../../lib/homework-review-contracts';
import { changeReviewRelease, checkReviewDraft, checkReviewVisibility, saveReviewGrade, type ReviewState } from './actions';
import styles from '../../homework.module.css';
import review from './review.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function ReviewEditor({ scope, student, revision, feedback }: {
  scope: ReviewScope; student: string; revision: number; feedback: HomeworkFeedback | null;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<ReviewState, FormData>((before, fields) => {
    if(before.kind==='error'&&before.visibilityUncertain){
      if(fields.get('intent')==='check-visibility'&&before.visibilityProof)return checkReviewVisibility(scope,student,before.visibilityProof);
      return before;
    }
    if (before.kind === 'unconfirmed' || before.kind === 'checked') {
      if (before.kind === 'unconfirmed' && fields.get('intent') === 'check-draft')
        return checkReviewDraft(scope, student, before.proof);
      return before;
    }
    if (fields.get('intent') === 'draft') return saveReviewGrade(scope, student, fields);
    if (fields.get('intent') === 'visibility') return changeReviewRelease(scope, student, fields);
    return { kind: 'error', message: 'Choose a feedback action.' };
  }, { kind: 'idle' });
  const blocked = !ready || pending || state.kind === 'conflict' || state.kind === 'unconfirmed' || state.kind === 'checked' || (state.kind==='error'&&state.visibilityUncertain===true);
  const isCurrent = feedback?.submissionRevision === revision;
  const maxed = feedback?.revision === Number.MAX_SAFE_INTEGER;
  return <div className={review.editor}>
    <form key={'grade-' + (feedback?.revision ?? 0)} aria-label="Save feedback draft" className={styles.form}
      action={action} onReset={(event) => event.preventDefault()}>
      <h3>Draft feedback</h3>
      <p className="hint">Saving never releases feedback. Only the verified student can see explicitly released feedback for their current answer.</p>
      <input type="hidden" name="intent" value="draft" />
      <input type="hidden" name="submissionRevision" value={revision} />
      <input type="hidden" name="expectedRevision" value={feedback?.revision ?? 0} />
      <div className={review.scores}>
        <label>Score<input name="score" type="number" inputMode="numeric" min={0} max={1000} step={1} required
          defaultValue={isCurrent ? feedback.score : undefined} disabled={blocked || maxed} /></label>
        <label>Maximum score<input name="maxScore" type="number" inputMode="numeric" min={1} max={1000} step={1} required
          defaultValue={isCurrent ? feedback.maxScore : undefined} disabled={blocked || maxed} /></label>
      </div>
      <label>Comment (optional)<textarea name="comment" maxLength={2000} defaultValue={isCurrent ? feedback.comment : ''}
        disabled={blocked || maxed} /></label>
      {feedback?.published && <label className="role-checkbox"><input type="checkbox" name="confirmWithdrawal" required disabled={blocked || maxed} />
        I confirm that saving withdraws the currently released feedback.</label>}
      <div className={styles.buttons}><button type="submit" className="button" disabled={blocked || maxed}>
        {pending ? 'Saving…' : 'Save draft feedback'}</button></div>
    </form>
    {feedback && (feedback.published || isCurrent) && <form key={'release-' + feedback.revision} aria-label="Feedback visibility"
      className={styles.form + ' ' + review.release} action={action}>
      <h3>Student visibility</h3>
      <input type="hidden" name="intent" value="visibility" />
      <input type="hidden" name="published" value={String(!feedback.published)} />
      <input type="hidden" name="expectedRevision" value={feedback.revision} />
      <label className="role-checkbox"><input type="checkbox" name="confirm" required disabled={blocked || maxed} />
        {feedback.published ? 'I confirm withdrawing this feedback from the student portal.' :
          'I confirm releasing the score and comment to this student.'}</label>
      <div className={styles.buttons}><button type="submit" className="button secondary" disabled={blocked || maxed}>
        {pending ? 'Saving…' : feedback.published ? 'Withdraw feedback' : 'Release feedback'}</button></div>
    </form>}
    {maxed && <p className="hint">This feedback has reached its revision limit and cannot be changed.</p>}
    {state.message && <p role={state.kind === 'success' || state.kind === 'checked' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {state.kind === 'unconfirmed' && <form aria-label="Check reviewed draft feedback" action={action}>
      <input type="hidden" name="intent" value="check-draft" />
      <button type="submit" className="button secondary" disabled={pending}>Check saved draft feedback</button>
    </form>}
    {state.kind==='error'&&state.visibilityUncertain&&state.visibilityProof&&<form aria-label="Check reviewed feedback visibility" action={action}>
      <input type="hidden" name="intent" value="check-visibility" />
      <button type="submit" className="button secondary" disabled={pending}>Check saved feedback visibility</button>
    </form>}
    {(state.kind === 'conflict' || state.kind === 'unconfirmed' || state.kind === 'checked'||(state.kind==='error'&&state.visibilityUncertain)) && <div className={styles.buttons}><button type="button" className="button secondary"
      onClick={() => window.location.reload()}>Reload submission</button></div>}
  </div>;
}
