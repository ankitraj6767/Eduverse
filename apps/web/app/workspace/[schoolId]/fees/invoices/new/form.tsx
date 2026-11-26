'use client';

import { useActionState, useSyncExternalStore } from 'react';
import { generateDraft, type InvoiceState } from '../actions';
import styles from '../../fees.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function GenerateDraftForm({ schoolId, plan, candidates }: {
  schoolId: string; plan: { id: string; label: string; revision: number };
  candidates: Array<{ id: string; displayName: string; studentNumber: string }> | null;
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [state, action, pending] = useActionState<InvoiceState, FormData>(
    (_previous, form) => generateDraft(schoolId, plan.id, form), { kind: 'idle' },
  );
  const blocked = !ready || pending || state.kind === 'conflict';
  return <form className={'panel ' + styles.panel} action={action} aria-label="Generate invoice draft" onReset={(event) => event.preventDefault()}>
    <h2>Choose the student</h2>
    <p className="hint">Fee plan: {plan.label}. The student must have a placement in the plan’s academic year and class. Existing invoices for the same plan and student are reused.</p>
    <input type="hidden" name="expectedPlanRevision" value={plan.revision} />
    <fieldset className={styles.fields} disabled={blocked}>
      {candidates ? <div><label htmlFor="draft-student">Student</label><select name="studentId" id="draft-student" required defaultValue="">
        <option value="" disabled>Choose a student</option>{candidates.map(({ id, displayName, studentNumber }) => <option key={id} value={id}>{studentNumber} · {displayName}</option>)}
      </select></div> : <div><label htmlFor="draft-student-id">Student ID</label><input id="draft-student-id" name="studentId" maxLength={36} required spellCheck={false} />
        <p className="hint">Your account cannot browse student records. Enter the exact authorized student ID.</p></div>}
      <label className="role-checkbox"><input type="checkbox" name="confirm" required />I confirm the selected student and fee plan.</label>
    </fieldset>
    <div className={styles.buttons}>
      <button className="button" type="submit" disabled={blocked}>{pending ? 'Generating…' : 'Generate draft'}</button>
      {state.kind === 'conflict' && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Reload fee plan</button>}
    </div>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
  </form>;
}
