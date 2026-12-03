'use client';

import Link from 'next/link';
import { useActionState, useState, useSyncExternalStore } from 'react';
import { reportCardDraftUrl, reportDraftUnconfirmedMessage, REPORT_REMARK_LIMIT, type ReportCardDraft, type ReportCardScope } from '../../../../../../../lib/report-card-draft-contracts';
import { withDraftRosterSource, type draftRosterSource } from '../../../../../../../lib/report-card-discovery-contracts';
import { reportSections, type ReportTemplate } from '../../../../../../../lib/report-template-contracts';
import { appendDraft, type CardSaveState } from './actions';
import styles from './draft.module.css';

const subscribe = () => () => {};
const clientSnapshot = () => true;
const serverSnapshot = () => false;
const reloadDraft = (kind: CardSaveState['kind']) => kind === 'conflict' || kind === 'unconfirmed';
const changedBase: CardSaveState = { kind: 'conflict',
  message: 'The draft changed while you were editing. Copy any remarks you want to keep, then open the latest draft.' };

export function ReportDraftForm({ scope, draft, template, canWritePrincipal, rosterSource }: {
  scope: ReportCardScope; draft: ReportCardDraft | null; template: ReportTemplate; canWritePrincipal: boolean;
  rosterSource?: ReturnType<typeof draftRosterSource>;
}) {
  const hydrated = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const teacherSection = template.sections.find(({ kind }) => kind === 'TEACHER_REMARKS');
  const principalSection = template.sections.find(({ kind }) => kind === 'PRINCIPAL_REMARKS');
  const [teacher, setTeacher] = useState(draft?.content.teacherRemarks ?? '');
  const [principal, setPrincipal] = useState(draft?.content.principalRemarks ?? '');
  const [confirmed, setConfirmed] = useState(false);
  const source = JSON.stringify([scope.schoolId, scope.yearId, scope.termId, scope.studentId, template.id, draft?.id ?? null, draft?.cardRevision ?? 0]);
  // A server refresh may keep this template-keyed editor and its local text mounted.
  const [editing] = useState(() => ({ source, scope, rosterSource, revision: draft?.cardRevision ?? 0 }));
  const sourceChanged = editing.source !== source;
  const [state, action, pending] = useActionState<CardSaveState, FormData>(
    async (previous, form) => {
      if (previous.kind === 'success' || reloadDraft(previous.kind)) return previous;
      if (sourceChanged) return changedBase;
      try {
        return await appendDraft(scope, form);
      } catch {
        return { kind: 'unconfirmed', message: reportDraftUnconfirmedMessage };
      }
    }, { kind: 'idle' });
  const protectedPrincipal = !canWritePrincipal && !!draft?.content.principalRemarks;
  const maxVersion = draft?.cardRevision === Number.MAX_SAFE_INTEGER;
  const disabled = !hydrated || pending || !!state.version || protectedPrincipal || maxVersion;
  const needsLatest = sourceChanged && state.kind !== 'success';
  const locked = disabled || sourceChanged || reloadDraft(state.kind);
  const omittedRemarks = (!!draft?.content.teacherRemarks && !teacherSection) || (!!draft?.content.principalRemarks && !principalSection);
  const omittedExams = template.sections.some(({ kind }) => kind === 'EXAM_RESULTS') ? 0 : draft?.content.exams.length ?? 0;
  const omittedAttendanceDays = template.sections.some(({ kind }) => kind === 'ATTENDANCE_SUMMARY') ? 0 :
    draft?.content.attendance.reduce((days, entry) => days + entry.recordedDays, 0) ?? 0;
  const omittedEvidence = omittedExams > 0 || omittedAttendanceDays > 0;
  const checkVersion = state.kind === 'unconfirmed' && editing.revision < Number.MAX_SAFE_INTEGER ? editing.revision + 1 : null;
  const omissionDescription = [
    ...(omittedEvidence ? ['omitted-draft-evidence-detail', 'omitted-draft-evidence-counts'] : []),
    ...(omittedRemarks ? ['omitted-draft-remarks'] : []),
  ].join(' ') || undefined;

  return <form className={'panel ' + styles.form + ' ' + styles.panel} action={action}
    onReset={(event) => event.preventDefault()} onSubmit={(event) => { if (locked) event.preventDefault(); }}
    aria-labelledby="draft-composer-heading">
    <h2 id="draft-composer-heading">{draft ? 'Save a new private draft' : 'Create a private draft'}</h2>
    <p className="hint">Template: {template.label}, version {template.version}. This does not publish the report card.</p>
    <ol className={styles.list} aria-label="Selected template section order">{template.sections.map((item, index) =>
      <li key={item.kind}>{index + 1}. {item.heading}{item.heading !== reportSections[item.kind] &&
        <span className="hint"> · {reportSections[item.kind]}</span>}</li>)}</ol>
    {draft && omittedEvidence && <section className={styles.item} aria-labelledby="omitted-draft-evidence">
      <h3 id="omitted-draft-evidence">Evidence this template would omit</h3>
      <p id="omitted-draft-evidence-detail">These entries are in draft version {draft.version} but won’t appear in the new private draft. Earlier drafts and school records stay unchanged.</p>
      <ul id="omitted-draft-evidence-counts">
        {omittedExams > 0 && <li>{omittedExams} captured exam {omittedExams === 1 ? 'result' : 'results'}</li>}
        {omittedAttendanceDays > 0 && <li>{omittedAttendanceDays} recorded attendance {omittedAttendanceDays === 1 ? 'day' : 'days'}</li>}
      </ul>
    </section>}
    {protectedPrincipal && <p className="hint">This report card already contains principal remarks. An authorized approver must save its next draft.</p>}
    {maxVersion && <p className="hint">This report card has reached the maximum supported version.</p>}
    {omittedRemarks && <p className="hint" id="omitted-draft-remarks">Existing remarks in omitted sections will not appear in the new draft. Earlier drafts stay unchanged.</p>}
    <fieldset className={styles.fields} disabled={disabled} aria-label="Private draft fields">
      <input type="hidden" name="templateId" value={template.id} />
      <input type="hidden" name="expectedRevision" value={editing.revision} />
      {teacherSection && <label>Teacher remarks
        <textarea name="teacherRemarks" rows={5} readOnly={needsLatest || state.kind === 'unconfirmed'} maxLength={REPORT_REMARK_LIMIT} value={teacher} onChange={(event) => setTeacher(event.target.value)} />
      </label>}
      {principalSection && (canWritePrincipal ? <label>Principal remarks
        <textarea name="principalRemarks" rows={5} readOnly={needsLatest || state.kind === 'unconfirmed'} maxLength={REPORT_REMARK_LIMIT} value={principal} onChange={(event) => setPrincipal(event.target.value)} />
      </label> : <p className="hint">Only an authorized approver can add principal remarks.</p>)}
      <label className={'role-checkbox ' + styles.check}>
        <input type="checkbox" name="confirm" aria-describedby={omissionDescription} checked={confirmed && !needsLatest} disabled={needsLatest} onChange={(event) => setConfirmed(event.target.checked)} required />
        I confirm that this saves a private snapshot using this exact template.
      </label>
    </fieldset>
    <div className={styles.buttons}>
      <button type="submit" className="button" disabled={locked}>
        {pending ? 'Saving…' : 'Save private draft'}
      </button>
      {(needsLatest || reloadDraft(state.kind)) && <a className="button secondary" href={withDraftRosterSource(reportCardDraftUrl(scope), rosterSource)}>Open latest draft</a>}
      {checkVersion !== null && <a className="button secondary" href={withDraftRosterSource(
        reportCardDraftUrl(editing.scope, { version: checkVersion, check: true }), editing.rosterSource)}>Check draft version {checkVersion}</a>}
      {state.version && <Link className="button secondary" prefetch={false}
        href={withDraftRosterSource(reportCardDraftUrl(scope, { version: state.version }), rosterSource)}>View saved draft version {state.version}</Link>}
    </div>
    {checkVersion !== null && <p className="hint">Checking this exact version does not retry the save. A recorded version is not proof that your request saved it.</p>}
    {needsLatest && !pending && !reloadDraft(state.kind) && <p role="alert" className="alert">{changedBase.message}</p>}
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'}
      className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
