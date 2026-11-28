'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { REPORT_CARD_APPROVE, type ReportCardScope } from '../../../../../../../../lib/report-card-draft-contracts';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportCardReviewUrl, reportReviewUnconfirmedMessage, type ReportReviewAction, type ReviewedReport } from '../../../../../../../../lib/report-card-review-contracts';
import { saveReportReview, type ReviewSaveState } from './actions';
import styles from '../draft.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;
const titles = { APPROVE: 'Approve', RELEASE: 'Release', WITHDRAW: 'Withdraw' };
const needsReload = (kind: ReviewSaveState['kind']) => kind === 'conflict' || kind === 'unconfirmed';

export function ReportReviewForm({ scope, report, canApprove, canPublish }: {
  scope: ReportCardScope; report: ReviewedReport; canApprove: boolean; canPublish: boolean;
}) {
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [selected, setSelected] = useState<ReportReviewAction | null>(null);
  const [confirmedTarget, setConfirmedTarget] = useState<string | null>(null);
  const [outdatedVersion, setOutdatedVersion] = useState<number>();
  const [state, action, pending] = useActionState<ReviewSaveState, FormData>(async (previous, form) => {
    if (needsReload(previous.kind)) return previous;
    let result: ReviewSaveState;
    try {
      result = await saveReportReview(scope, form);
    } catch {
      result = { kind: 'unconfirmed', message: reportReviewUnconfirmedMessage };
    }
    if (result.kind === 'outdated') setOutdatedVersion(report.current.version);
    if (result.kind !== 'error') {
      setSelected(null);
      setConfirmedTarget(null);
    }
    return result;
  }, { kind: 'idle' });
  const grants = [...(canApprove ? [REPORT_CARD_APPROVE] : []), ...(canPublish ? [REPORT_CARD_PUBLISH] : [])];
  const outdated = outdatedVersion === report.current.version;
  const options = availableReviewActions(report.review, report.current.version, grants)
    .filter(({ action: value }) => !outdated || value === 'WITHDRAW');
  const current = options.find((item) => item.action === selected);
  // A streamed refresh can keep this client component mounted while replacing the report.
  // Consent belongs to the exact visible action, not just the selected radio's action name.
  const target = current ? JSON.stringify([scope.schoolId, scope.yearId, scope.termId, scope.studentId,
    report.current.id, report.review.reviewRevision, current.action, current.version]) : null;
  const confirmed = target !== null && confirmedTarget === target;
  const locked = !hydrated || pending || needsReload(state.kind);

  return <form className={'panel ' + styles.panel + ' ' + styles.form} action={action}
    onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (locked || !confirmed) event.preventDefault(); }}
    aria-labelledby="report-review-action-title">
    <h2 id="report-review-action-title">Review actions</h2>
    <p className="hint">Approval does not reveal a report. Release shares only the selected approved version with the verified student and linked guardians. No notifications are sent.</p>
    {outdated && state.kind !== 'outdated' && <p className="hint">A fresh draft is needed to approve or release.</p>}
    {!options.length ? <p className="hint">{canApprove || canPublish ? 'No actions are available for this report card right now.' : 'You can view the status but cannot approve, release or withdraw this report card.'}</p> :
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
      {needsReload(state.kind) && <a className="button secondary" href={reportCardReviewUrl(scope)}>Reload review status</a>}
    </div>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
