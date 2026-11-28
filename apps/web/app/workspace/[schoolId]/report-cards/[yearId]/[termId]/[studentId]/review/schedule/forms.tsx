'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import type { ReportCardScope } from '../../../../../../../../../lib/report-card-draft-contracts';
import type { ReviewedReport } from '../../../../../../../../../lib/report-card-review-contracts';
import { approvedForSchedule, reportScheduleTime, reportScheduleUrl, reportScheduleUnconfirmedMessage, type ReportSchedule } from '../../../../../../../../../lib/report-card-schedule-contracts';
import { changeReleaseSchedule, type ScheduleSaveState } from './actions';
import styles from '../../draft.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;
const needsReload = (state: ScheduleSaveState) => state.kind === 'conflict' || state.kind === 'unconfirmed';

export function ReleaseScheduleForms({ scope, reviewed, schedule }: {
  scope: ReportCardScope; reviewed: ReviewedReport; schedule: ReportSchedule | null;
}) {
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [date, setDate] = useState('');
  const [saveConfirmed, setSaveConfirmed] = useState(false);
  const [cancelConfirmed, setCancelConfirmed] = useState(false);
  const [state, dispatch, pending] = useActionState<ScheduleSaveState, FormData>(async (previous, form) => {
    if (needsReload(previous)) return previous;
    let result: ScheduleSaveState;
    try {
      result = await changeReleaseSchedule(scope, form);
    } catch {
      // A client-side transport rejection cannot establish whether the change reached the server.
      return { kind: 'unconfirmed', message: reportScheduleUnconfirmedMessage };
    }
    if (result.kind === 'success') {
      setDate('');
      setSaveConfirmed(false);
      setCancelConfirmed(false);
    }
    return result;
  }, { kind: 'idle' });
  const parsed = reportScheduleTime.safeParse(date);
  const canChange = (schedule?.scheduleRevision ?? 0) < Number.MAX_SAFE_INTEGER;
  const canSave = canChange && approvedForSchedule(reviewed);
  const canCancel = canChange && schedule?.state === 'PENDING';
  const locked = !hydrated || pending || needsReload(state);
  const actionLabel = schedule?.state === 'PENDING' ? 'Replace pending release' : 'Schedule release';

  return <div className={styles.layout}>
    {canSave ? <form className={'panel ' + styles.panel + ' ' + styles.form} action={dispatch}
      onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (locked) event.preventDefault(); }}
      aria-labelledby="save-schedule-heading">
      <h2 id="save-schedule-heading">{actionLabel}</h2>
      <p className="hint">Approved version {reviewed.current.version}. The worker rechecks permissions, the exact approval and source records before release.</p>
      {schedule?.state === 'PENDING' && <p className="hint">Saving replaces the pending release listed above.</p>}
      <fieldset className={styles.fields} disabled={locked}>
        <input type="hidden" name="intent" value="save" />
        <input type="hidden" name="version" value={reviewed.current.version} />
        <input type="hidden" name="expectedReviewRevision" value={reviewed.review.reviewRevision} />
        <input type="hidden" name="expectedScheduleRevision" value={schedule?.scheduleRevision ?? 0} />
        <label htmlFor="release-time">Release time with UTC offset</label>
        <input id="release-time" name="publishAt" type="text" required autoComplete="off" spellCheck={false} maxLength={22}
          placeholder="2027-02-12T09:00+05:30" aria-describedby="release-time-format"
          value={date} onChange={(event) => { setDate(event.target.value); setSaveConfirmed(false); }} />
        <p id="release-time-format" className="hint">Use YYYY-MM-DDTHH:mm+HH:MM, an explicit negative offset, or Z for UTC. Choose a future time within 365 days.</p>
        {parsed.success && <p className="hint">UTC equivalent: <time dateTime={new Date(parsed.data).toISOString()}>{new Date(parsed.data).toISOString()}</time></p>}
        <label className={'role-checkbox ' + styles.check}><input type="checkbox" name="confirm" checked={saveConfirmed}
          onChange={(event) => setSaveConfirmed(event.target.checked)} required />
          I confirm that this exact approved version may become visible to the verified student and linked guardians at or after this time.
        </label>
      </fieldset>
      <button type="submit" className="button" disabled={locked || !parsed.success || !saveConfirmed}>{pending ? 'Applying…' : actionLabel}</button>
    </form> : <section className={'panel ' + styles.panel}>
      <h2>Scheduling not available for the current version</h2>
      <p className="hint">{canChange ? 'Only a current, approved version that has not yet been released can be scheduled.' :
        'The schedule reached its maximum supported revision.'}</p>
    </section>}
    {canCancel && <form className={'panel ' + styles.panel + ' ' + styles.form} action={dispatch}
      onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (locked) event.preventDefault(); }}
      aria-labelledby="cancel-schedule-heading">
      <h2 id="cancel-schedule-heading">Cancel pending release</h2>
      <p className="hint">Cancels the pending release of version {schedule.cardVersion}. It does not withdraw any previously released version.</p>
      <fieldset className={styles.fields} disabled={locked}>
        <input type="hidden" name="intent" value="cancel" />
        <input type="hidden" name="expectedScheduleRevision" value={schedule.scheduleRevision} />
        <label className={'role-checkbox ' + styles.check}><input type="checkbox" name="confirm" checked={cancelConfirmed}
          onChange={(event) => setCancelConfirmed(event.target.checked)} required />I confirm cancellation of this exact pending release.</label>
      </fieldset>
      <button type="submit" className="button secondary" disabled={locked || !cancelConfirmed}>{pending ? 'Applying…' : 'Cancel pending release'}</button>
    </form>}
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {needsReload(state) && <p><a className="button secondary" href={reportScheduleUrl(scope)}>Reload schedule</a></p>}
  </div>;
}
