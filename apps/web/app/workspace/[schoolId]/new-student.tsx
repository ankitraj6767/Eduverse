'use client';

import { useActionState, useEffect, useRef, useState } from 'react';
import { StudentCsvLocalPreview } from './student-csv-local-preview';
import { addStudent, type CreateState } from './actions';

export function NewStudent({ schoolId }: { schoolId: string }) {
  const [state, action, pending] = useActionState<CreateState, FormData>(addStudent.bind(null, schoolId), { kind: 'idle' });
  const details = useRef<HTMLDetailsElement>(null);
  const [expanded, setExpanded] = useState(false);
  useEffect(() => {
    setExpanded(details.current?.open === true);
  }, []);
  return <details ref={details} className="panel create-student" onToggle={(event) => setExpanded(event.currentTarget.open)}>
    <summary>Add student</summary>
    <form action={action} className="student-form">
      <div><label htmlFor="student-number">Student number</label>
        <input id="student-number" name="studentNumber" required maxLength={40} autoComplete="off" aria-describedby="student-number-hint" />
        <p className="hint" id="student-number-hint">Use letters, numbers, dots, underscores, or hyphens. Begin with a letter or number.</p>
      </div>
      <div><label htmlFor="student-name">Display name</label>
        <input id="student-name" name="displayName" required maxLength={160} autoComplete="off" />
      </div>
      <button className="button" type="submit" disabled={pending}>{pending ? 'Saving…' : 'Create student record'}</button>
      {state.message && <p className={state.kind === 'error' ? 'alert' : 'success'} role={state.kind === 'error' ? 'alert' : 'status'}>{state.message}</p>}
    </form>
    <p className="hint"><a className="text-link" href={'/workspace/'+encodeURIComponent(schoolId)+'/student-record-sample.csv'}>
      Download sample student CSV
    </a>. The file contains a fictional example for these two fields. Eduverse does not upload or import it.</p>
    {expanded && <StudentCsvLocalPreview key={schoolId} />}
  </details>;
}
