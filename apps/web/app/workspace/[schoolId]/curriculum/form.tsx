'use client';

import { useActionState, useState, useSyncExternalStore } from 'react';
import { saveCurriculum, type CurriculumState } from './actions';

const subscribe = () => () => {};
const serverSnapshot = () => false;
const clientSnapshot = () => true;

export function CurriculumForm({ kind, schoolId, year }: {
  kind: 'term' | 'subject'; schoolId: string; year: { id: string; startsOn: string; endsOn: string };
}) {
  const ready = useSyncExternalStore(subscribe, clientSnapshot, serverSnapshot);
  const [version, setVersion] = useState(0);
  const [state, action, pending] = useActionState<CurriculumState, FormData>(async (_previous, form) => {
    const result = await saveCurriculum(schoolId, year.id, kind, form);
    if (result.kind === 'success') setVersion((value) => value + 1);
    return result;
  }, { kind: 'idle' });
  const term = kind === 'term';
  return <form className="panel academic-form" action={action} onReset={(event) => event.preventDefault()}
    aria-label={term ? 'New term' : 'New subject'}>
    <h2>{term ? 'New term' : 'New subject'}</h2>
    <fieldset key={version} className="academic-fields" disabled={!ready || pending}>
      <div><label htmlFor={kind + '-label'}>{term ? 'Term name' : 'Subject name'}</label>
        <input id={kind + '-label'} name="label" maxLength={100} required /></div>
      {term ? <>
        <div><label htmlFor="term-start">Start date</label><input id="term-start" type="date" name="startsOn" min={year.startsOn} max={year.endsOn} required /></div>
        <div><label htmlFor="term-end">End date</label><input id="term-end" type="date" name="endsOn" min={year.startsOn} max={year.endsOn} required /></div>
      </> : <div><label htmlFor="subject-code">Subject code</label>
        <input id="subject-code" name="code" maxLength={24} required autoCapitalize="characters" aria-describedby="subject-code-hint" />
        <p id="subject-code-hint" className="hint">Start with a letter or number. Hyphens and underscores are allowed. Codes are saved in uppercase.</p></div>}
    </fieldset>
    <button className="button" type="submit" disabled={!ready || pending}>{pending ? 'Saving…' : term ? 'Create term' : 'Create subject'}</button>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
