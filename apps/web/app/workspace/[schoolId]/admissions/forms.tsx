'use client';

import { useActionState, useEffect, useRef, useSyncExternalStore } from 'react';
import { outcomeLabels, type AdmissionCaseView } from '../../../../lib/admission-contracts';
import { addAdmissionCase, changeAdmissionCase, type AdmissionState } from './actions';

const subscribe = () => () => {};
function useReady() { return useSyncExternalStore(subscribe, () => true, () => false); }
function mustReloadCase(state: AdmissionState) {
  return state.kind === 'conflict' || state.kind === 'unconfirmed' || state.kind === 'success';
}

export function AdmissionIntakeForm({school, pipelines}: {school: string; pipelines: readonly {id: string; label: string}[]}) {
  const ready = useReady();
  const [state, action, pending] = useActionState<AdmissionState, FormData>(
    // An intake event can already be queued when the first acknowledgement is lost.
    (previous, fields) => previous.kind === 'unconfirmed' ? previous : addAdmissionCase(school, previous, fields),
    {kind: 'idle'},
  );
  const needsReview = state.kind === 'unconfirmed';
  const locked = !ready || pending || needsReview;
  return <form action={action} className="panel academic-form" aria-labelledby="new-case-heading"
    onSubmit={(event) => { if (locked) event.preventDefault(); }}>
    <h2 id="new-case-heading">Open an admission case</h2>
    <fieldset className="academic-fields" disabled={locked} aria-label="Admission case fields">
      <div><label htmlFor="applicant">Applicant name</label><input id="applicant" name="applicantName" maxLength={160} required autoComplete="off" /></div>
      <div><label htmlFor="case-ref">Case reference</label><input id="case-ref" name="reference" maxLength={40} required /></div>
      <div><label htmlFor="pipeline-choice">Admission pipeline</label>
        <select id="pipeline-choice" name="pipelineId" required defaultValue="">
          <option disabled value="">Choose a pipeline</option>
          {pipelines.map((entry) => <option key={entry.id} value={entry.id}>{entry.label}</option>)}
        </select></div>
    </fieldset>
    <button className="button" disabled={locked} type="submit">{pending ? 'Creating…' : 'Create admission case'}</button>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
    {needsReview && <a className="button secondary" href={'/workspace/' + encodeURIComponent(school) + '/admissions'}>Review admissions list</a>}
  </form>;
}

export function AdmissionUpdateForm({school, caseId, revision, operation, stages, returnContext}: {
  school: string; caseId: string; revision: number; operation: 'move' | 'enroll';
  stages?: readonly {key: string; label: string; outcome: AdmissionCaseView['outcome']}[];
  returnContext?: {caseListAfter?: string; revisionAfter?: number};
}) {
  const ready = useReady();
  const enrolling = operation === 'enroll';
  const submittedForm = useRef<HTMLFormElement | null>(null);
  const reloadCase = useRef<HTMLButtonElement | null>(null);
  const [state, action, pending] = useActionState<AdmissionState, FormData>(async (previous, fields) => {
    // A second submission may already be queued before the first result
    // disables this form. A confirmed move also consumes the old revision;
    // the verified case revision keys a fresh move form on revalidation.
    if (mustReloadCase(previous)) return previous;
    try {
      return await changeAdmissionCase(school, caseId, operation, previous, fields, returnContext);
    } catch {
      const change = enrolling ? 'enrollment' : 'the stage change';
      return {kind: 'unconfirmed', message: 'Could not confirm ' + change + '. Reload the case and check the current status before trying again.'};
    }
  }, {kind: 'idle'});
  const label = enrolling ? 'Enroll student' : 'Move case';
  const enrollmentConfirmed = enrolling && state.kind === 'success';
  const needsReload = mustReloadCase(state);
  const locked = !ready || pending || needsReload;
  const moveConflict = !enrolling && state.kind === 'conflict';
  const conflictDescription = moveConflict && state.message ? 'move-conflict-feedback' : undefined;
  useEffect(() => {
    if (pending) return;
    const form = submittedForm.current;
    submittedForm.current = null;
    const target = reloadCase.current;
    if (!moveConflict || !form || !target || !form.contains(target)) return;
    const {activeElement, body} = form.ownerDocument;
    // The disabled controls can drop focus to the body; don't interrupt another control.
    if (activeElement === body || form.contains(activeElement)) target.focus();
  }, [moveConflict, pending, state]);
  return <form action={action} className="panel academic-form" aria-labelledby={'heading-' + operation}
    onSubmit={(event) => {
      if (locked) { event.preventDefault(); return; }
      if (!enrolling) {
        const form = event.currentTarget;
        submittedForm.current = form.contains(form.ownerDocument.activeElement) ? form : null;
      }
    }}>
    <h2 id={'heading-' + operation}>{label}</h2>
    <input type="hidden" name="revision" value={revision} />
    <fieldset className="academic-fields" disabled={locked} aria-label={label + ' fields'}>
      {operation === 'move' ? <div><label htmlFor="case-next">Next stage</label>
        <select id="case-next" name="targetStage" required defaultValue="">
          <option disabled value="">Choose a permitted stage</option>
          {stages?.map((stage) => <option key={stage.key} value={stage.key}>{stage.label}{stage.outcome === 'OPEN' ? '' : ' (final decision: ' + outcomeLabels[stage.outcome] + ')'}</option>)}
        </select></div> : <div><label htmlFor="new-student-number">New student number</label>
        <input id="new-student-number" name="studentNumber" maxLength={40} required />
        <p className="hint">Enrollment creates a student record using the applicant’s name.</p></div>}
    </fieldset>
    <button className="button" type="submit" disabled={locked}>{pending ? 'Saving…' : label}</button>
    {state.message && <p id={conflictDescription} role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {enrolling && state.kind === 'unconfirmed' && state.enrollmentCheck &&
      <a className="button secondary" href={state.enrollmentCheck}>Check recorded enrollment</a>}
    {needsReload && <button ref={moveConflict ? reloadCase : undefined} aria-describedby={conflictDescription}
      type="button" className="button secondary" onClick={() => window.location.reload()}>{enrollmentConfirmed ? 'Check enrolled student' : 'Reload case'}</button>}
  </form>;
}
