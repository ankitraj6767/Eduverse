'use client';

import { useId, useState, useSyncExternalStore, useTransition } from 'react';
import { attendanceStatusLabels, type AttendanceStatus } from '../../../../../lib/attendance-contracts';
import { attendanceBatchUrl, eligibleForBatch, prepareBatch, type AttendanceBatchContext, type AttendanceDraft } from '../../../../../lib/attendance-batch-contracts';
import { correctionsUrl } from '../../../../../lib/attendance-correction-contracts';
import { reloadAttendanceBatch, saveAttendanceBatch, type BatchOutcome, type BatchSnapshot } from './actions';
import styles from './editor.module.css';

const subscribe = () => () => {};
const yes = () => true;
const no = () => false;

export function BatchEditor({ context, initial, canRequestCorrection }: {
  context: AttendanceBatchContext; initial: BatchSnapshot; canRequestCorrection: boolean;
}) {
  const uid = useId();
  const hydrated = useSyncExternalStore(subscribe, yes, no);
  const [snapshot, setSnapshot] = useState(initial);
  const [draft, setDraft] = useState<AttendanceDraft>({});
  const [confirmed, setConfirmed] = useState(false);
  const [outcome, setOutcome] = useState<BatchOutcome>({ kind: 'idle' });
  const [refreshNote, setRefreshNote] = useState<{ text: string; error: boolean }>();
  const [pending, start] = useTransition();
  const { caps, rows, next } = snapshot;
  const batch = prepareBatch(rows, draft, caps);
  const blocked = ['closed', 'stale', 'policy', 'unconfirmed'].includes(outcome.kind);
  const countText = batch.length === 1 ? '1 attendance change' : `${batch.length} attendance changes`;
  const changed = (student: string, status: string) => {
    setConfirmed(false); setRefreshNote(undefined); setOutcome({ kind: 'idle' });
    setDraft((old) => {
      const updated = { ...old };
      if (Object.hasOwn(attendanceStatusLabels, status)) updated[student] = status as AttendanceStatus;
      else delete updated[student];
      return updated;
    });
  };
  const refresh = () => start(async () => {
    setConfirmed(false); setRefreshNote(undefined);
    const latest = await reloadAttendanceBatch(context).catch(() => ({
      kind: 'error' as const, message: 'We could not reload the roster. Your draft has not been cleared.',
    }));
    if (latest.kind === 'denied') { setOutcome(latest); setDraft({}); return; }
    if (latest.kind === 'error') { setRefreshNote({ text: latest.message, error: true }); return; }
    const kept = prepareBatch(latest.snapshot.rows, draft, latest.snapshot.caps);
    const skipped = batch.length - kept.length;
    setDraft(Object.fromEntries(kept.map(({ studentId, status }) => [studentId, status])));
    setSnapshot(latest.snapshot);
    setOutcome({ kind: 'idle' });
    setRefreshNote({ error: false, text: 'Current marks reloaded. Review and re-confirm any remaining changes before saving.' +
      (skipped > 0 ? ' Some selections are already recorded, no longer on this page, or no longer eligible.' : '') });
  });
  const submit = () => {
    if (!hydrated || pending || !confirmed || !batch.length || blocked) return;
    start(async () => {
      setConfirmed(false); setRefreshNote(undefined);
      // A failed response does not tell us whether the server committed the batch.
      const result = await saveAttendanceBatch(context, { marks: batch }, confirmed).catch(() => ({
        kind: 'unconfirmed' as const, message: 'We could not confirm whether the batch saved. Reload current marks before trying again.',
      }));
      setOutcome(result);
      if (result.kind === 'denied') setDraft({});
      if (result.kind === 'saved') {
        const written = new Map(result.output.marks.map((mark) => [mark.studentId, mark]));
        setSnapshot((prior) => ({ ...prior, rows: prior.rows.map((row) => {
          const mark = written.get(row.studentId);
          return mark ? { ...row, status: mark.status, revision: mark.revision } : row;
        }) }));
        setDraft({});
      }
    });
  };

  return <section className="panel" aria-labelledby={uid + '-title'}>
    <h2 id={uid + '-title'}>Choose marks to save</h2>
    {outcome.kind !== 'denied' && <>
      <p className="hint">Choose a status only for each learner you want to update. Unselected learners and other roster pages are not changed.</p>
      {caps.closed && <p className="alert" role="status">Attendance marking is closed for this day. Recorded marks are shown for reference.</p>}
      {caps.requiresApprovalForExisting && <p className="hint">Previously recorded marks require an approved correction. This batch can only add new marks.
        {' '}{canRequestCorrection ? <a href={correctionsUrl(context)}>Attendance corrections</a> : 'Ask an administrator for correction access.'}</p>}
      <form aria-label="Batch attendance changes" onSubmit={(event) => { event.preventDefault(); submit(); }}>
        <fieldset className={styles.selection} disabled={!hydrated || pending || blocked || caps.closed}>
          <legend className="sr-only">Attendance selections</legend>
          {rows.length > 0 ? <ul className={styles.roster} role="list">
            {rows.map((row) => {
              const field = uid + '-' + row.studentId;
              return <li key={row.studentId} className={styles.row}>
                <div><strong>{row.displayName}</strong><p className="hint">Student number: {row.studentNumber}</p>
                  <p className="hint">Current: {row.status ? attendanceStatusLabels[row.status] : 'Not marked'}</p></div>
                {eligibleForBatch(row, caps) && <div><label htmlFor={field}>New status<span className="sr-only"> for {row.displayName} ({row.studentNumber})</span></label>
                  <select id={field} value={draft[row.studentId] ?? ''} onChange={(event) => changed(row.studentId, event.target.value)}>
                    <option value="">Leave unchanged</option>
                    {Object.entries(attendanceStatusLabels).filter(([value]) => value !== row.status)
                      .map(([value, label]) => <option key={value} value={value}>{label}</option>)}
                  </select></div>}
              </li>;
            })}
          </ul> : <p>No learners are listed on this roster page.</p>}
          {!caps.closed && rows.some((row) => eligibleForBatch(row, caps)) && <div className={styles.confirm}>
            <label><input type="checkbox" checked={confirmed} disabled={!batch.length}
              onChange={(event) => setConfirmed(event.target.checked)} /> Confirm {countText} for this class and date</label>
            <button className="button" type="submit" disabled={!confirmed || !batch.length}>Save selected marks</button>
            {!!batch.length && <button className="button secondary" type="button" onClick={() => {
              setDraft({}); setConfirmed(false); setRefreshNote(undefined);
            }}>Clear selections</button>}
          </div>}
        </fieldset>
      </form>
      <p className="hint" aria-live="polite">{countText} selected.</p>
      {blocked && <p><button className="button secondary" type="button" onClick={refresh} disabled={!hydrated || pending}>Reload current marks</button></p>}
      {pending && <p role="status">Working…</p>}
      {(context.after || next) && (batch.length ? <p className="hint">Save or clear selections to open another roster page.</p> :
        <nav className="workspace-tools academic-pages" aria-label="Batch roster pages">
          {context.after && <a className="button secondary" href={attendanceBatchUrl(context, context.view)}>First roster page</a>}
          {next && <a className="button secondary" href={attendanceBatchUrl(context, context.view, next)}>Next roster page</a>}
        </nav>)}
    </>}
    {outcome.kind !== 'idle' && <p role={outcome.kind === 'saved' ? 'status' : 'alert'}
      className={outcome.kind === 'saved' ? 'success' : 'alert'}>{outcome.message}</p>}
    {refreshNote && <p role={refreshNote.error ? 'alert' : 'status'} className={refreshNote.error ? 'alert' : 'success'}>{refreshNote.text}</p>}
  </section>;
}
