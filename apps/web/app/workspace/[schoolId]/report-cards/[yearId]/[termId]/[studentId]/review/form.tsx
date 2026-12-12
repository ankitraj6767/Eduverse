'use client';

import { useActionState, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { REPORT_CARD_APPROVE, type ReportCardScope } from '../../../../../../../../lib/report-card-draft-contracts';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportReviewInput, reportReviewUnconfirmedMessage, type ReportReviewAction, type ReviewedReport } from '../../../../../../../../lib/report-card-review-contracts';
import { saveReportReview, type ReviewSaveState } from './actions';
import styles from '../draft.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;
const titles = { APPROVE: 'Approve', RELEASE: 'Release', WITHDRAW: 'Withdraw' };
const needsReload = (kind: ReviewSaveState['kind']) => kind === 'conflict' || kind === 'unconfirmed';

type ConfirmedReview = { card: string; revision: number; action: ReportReviewAction; version: number };
type OutdatedDraft = { card: string; version: number };
type ReviewFormState = ReviewSaveState & { completion?: ConfirmedReview; releaseCheckCard?: string; outdatedDraft?: OutdatedDraft };

export function ReportReviewForm({ scope, report, canApprove, canPublish, reloadHref }: {
  scope: ReportCardScope; report: ReviewedReport; canApprove: boolean; canPublish: boolean; reloadHref: string;
}) {
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [selected, setSelected] = useState<ReportReviewAction | null>(null);
  const [confirmedTarget, setConfirmedTarget] = useState<string | null>(null);
  const card = JSON.stringify([scope.schoolId, scope.yearId, scope.termId, scope.studentId, report.current.id]);
  const revision = report.review.reviewRevision;
  const submittedRelease = useRef<{ form: HTMLFormElement; card: string } | null>(null);
  const reloadReview = useRef<HTMLAnchorElement | null>(null);
  const [state, action, pending] = useActionState<ReviewFormState, FormData>(async (previous, form) => {
    if (needsReload(previous.kind)) return previous;
    const submitted = reportReviewInput.safeParse({
      action: form.get('reviewAction'), version: form.get('version'), expectedReviewRevision: form.get('expectedReviewRevision'),
    });
    const outdated = previous.outdatedDraft?.card === card ? previous.outdatedDraft : undefined;
    // Display state may not have rendered yet when another confirmed callback was already queued.
    if (outdated && submitted.success && submitted.data.action !== 'WITHDRAW' && submitted.data.version === outdated.version) return previous;
    const alreadyConfirmed = previous.completion;
    // A confirmed action consumes the entire old review revision, including
    // sibling choices. Do not let a queued stale input erase its receipt.
    if (alreadyConfirmed?.card === card && (revision <= alreadyConfirmed.revision ||
        (submitted.success && submitted.data.expectedReviewRevision <= alreadyConfirmed.revision))) return previous;
    let result: ReviewSaveState;
    try {
      result = await saveReportReview(scope, form);
    } catch {
      result = { kind: 'unconfirmed', message: reportReviewUnconfirmedMessage };
    }
    const outdatedDraft = result.kind === 'outdated' && submitted.success && submitted.data.action !== 'WITHDRAW'
      ? { card, version: submitted.data.version } : outdated;
    const scopedResult = outdatedDraft ? { ...result, outdatedDraft } : result;
    if (result.kind !== 'error') {
      setSelected(null);
      setConfirmedTarget(null);
    }
    if (result.kind === 'success' && submitted.success) {
      const { action, version, expectedReviewRevision } = submitted.data;
      return { ...scopedResult, completion: { card, action, version, revision: expectedReviewRevision } };
    }
    return result.kind === 'unconfirmed' && result.releaseCheck ? { ...scopedResult, releaseCheckCard: card } : scopedResult;
  }, { kind: 'idle' });
  const completion = state.completion?.card === card ? state.completion : undefined;
  const awaitingLatest = completion !== undefined && revision <= completion.revision;
  const matchesCompletedAction = completion && revision === completion.revision + 1 &&
    (completion.action === 'APPROVE' ? report.review.approvedVersion === completion.version :
      report.review.releasedVersion === (completion.action === 'WITHDRAW' ? null : completion.version));
  const outdated = state.outdatedDraft?.card === card && state.outdatedDraft.version === report.current.version;
  const message = (state.kind !== 'outdated' || outdated) && (!state.completion || awaitingLatest || matchesCompletedAction)
    ? state.message : undefined;
  const grants = [...(canApprove ? [REPORT_CARD_APPROVE] : []), ...(canPublish ? [REPORT_CARD_PUBLISH] : [])];
  const options = awaitingLatest ? [] : availableReviewActions(report.review, report.current.version, grants)
    .filter(({ action: value }) => !outdated || value === 'WITHDRAW');
  const current = options.find((item) => item.action === selected);
  // A streamed refresh can keep this client component mounted while replacing the report.
  // Consent belongs to the exact visible action, not just the selected radio's action name.
  const target = current ? JSON.stringify([scope.schoolId, scope.yearId, scope.termId, scope.studentId,
    report.current.id, report.review.reviewRevision, current.action, current.version]) : null;
  const confirmed = target !== null && confirmedTarget === target;
  const locked = !hydrated || pending || needsReload(state.kind);
  const unconfirmed = state.kind === 'unconfirmed';
  const reloadDescription = unconfirmed && message ? 'report-review-unconfirmed' : undefined;
  useEffect(() => {
    if (pending) return;
    const submission = submittedRelease.current;
    submittedRelease.current = null;
    const link = reloadReview.current;
    if (!unconfirmed || !submission || submission.card !== card || !link || !submission.form.contains(link)) return;
    const { activeElement, body } = submission.form.ownerDocument;
    if (activeElement === body || submission.form.contains(activeElement)) link.focus();
  }, [card, pending, state, unconfirmed]);

  return <form className={'panel ' + styles.panel + ' ' + styles.form} action={action}
    onReset={(event) => event.preventDefault()} onSubmit={(event) => {
      if (locked || !confirmed) { event.preventDefault(); return; }
      const form = event.currentTarget;
      submittedRelease.current = current?.action === 'RELEASE' && form.contains(form.ownerDocument.activeElement) ? { form, card } : null;
    }}
    aria-labelledby="report-review-action-title">
    <h2 id="report-review-action-title">Review actions</h2>
    <p className="hint">Approval does not reveal a report. Release shares only the selected approved version with the verified student and linked guardians. No notifications are sent.</p>
    {outdated && state.kind !== 'outdated' && <p className="hint">A fresh draft is needed to approve or release.</p>}
    {awaitingLatest ? <p className="hint">The review details above have not updated. Reload them before taking another action.</p> :
      !options.length ? <p className="hint">{canApprove || canPublish ? 'No actions are available for this report card right now.' : 'You can view the status but cannot approve, release or withdraw this report card.'}</p> :
      <fieldset className={styles.fields} disabled={locked}>
        <legend>Choose an action</legend>
        {options.map(({ action: value, version }) => <label className={'role-checkbox ' + styles.check} key={value}>
          <input type="radio" name="reviewAction" value={value} checked={selected === value} required onChange={() => {
            setSelected(value);
            setConfirmedTarget(null);
          }} />{titles[value]} version {version}
        </label>)}
        <input type="hidden" name="expectedReviewRevision" value={report.review.reviewRevision} />
        {current && <>
          <input type="hidden" name="version" value={current.version} />
          <label className={'role-checkbox ' + styles.check}><input type="checkbox" name="confirm" required checked={confirmed}
            onChange={(event) => setConfirmedTarget(event.target.checked ? target : null)} />
            {current.action === 'APPROVE' ? 'I confirm that I reviewed this exact draft.' :
              current.action === 'RELEASE' ? 'I confirm that verified students and linked guardians may see this exact version.' :
                'I confirm that the currently released version will no longer be visible to students or guardians.'}
          </label>
        </>}
      </fieldset>}
    <div className={styles.buttons}>
      {!!options.length && <button type="submit" className="button" disabled={locked || !current || !confirmed}>
        {pending ? 'Applying…' : current ? titles[current.action] + ' version ' + current.version : 'Apply selected action'}
      </button>}
      {unconfirmed && canPublish && state.releaseCheckCard === card && state.releaseCheck && <a className="button secondary" href={state.releaseCheck}>Check this exact release</a>}
      {(needsReload(state.kind) || awaitingLatest) && <a ref={unconfirmed ? reloadReview : undefined} aria-describedby={reloadDescription}
        className="button secondary" href={reloadHref}>Reload review status</a>}
    </div>
    {message && <p id={reloadDescription} role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{message}</p>}
  </form>;
}
